// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

import android.net.LocalServerSocket
import android.net.LocalSocket
import android.net.LocalSocketAddress
import android.os.ParcelFileDescriptor
import android.system.Os
import android.util.Log
import java.io.File
import java.io.FileDescriptor
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.file.Files
import java.nio.file.LinkOption
import java.nio.file.Paths
import java.nio.file.attribute.PosixFilePermission
import java.util.Base64
import java.util.Collections
import java.util.concurrent.ConcurrentHashMap
import org.json.JSONArray
import org.json.JSONObject

/**
 * T462: host side of the guest `lodos-bwrap` shim (DroidDeck bwrap client, `native/flatpak-bwrap`).
 * Port of `lodos-bwrap-spawner.py` to the app: Flatpak's bwrap requests run in a guest-uid proot
 * sibling, because nested proot hangs in the guest.
 *
 * Wire (`<filesDir>/run/bwrap-spawner.sock`, guest `/run/lodos/bwrap-spawner.sock`):
 * client sends uint32 BE length + JSON {argv, env, cwd, ops} and then 3 stdio fds via SCM_RIGHTS;
 * server replies with one int32 BE exit code (128+sig for signals, 1 on request error).
 */
class BwrapSpawnerSocketServer(
    private val socketFile: File,
    private val pathsProvider: () -> GuestPaths,
    private val extraBindsProvider: () -> List<Pair<String, String>> = { emptyList() },
) {
    companion object {
        const val TAG = "LodOS.BwrapSpawner"
        const val SOCKET_NAME = "bwrap-spawner.sock"
        /** Guest path of the lodos-bwrap copy visible inside flatpak sandboxes (guest /etc is shared, /usr is not). */
        const val SANDBOX_SHIM = "/etc/lodos/lodos-bwrap"
        const val MAX_REQUEST_BYTES = 4 * 1024 * 1024
        private const val SIGTERM = 15
        /** /etc dirs flatpak takes from the runtime (/usr/etc). Allowlist: add `pki` only after verifying SSL_CERT_FILE can go. */
        private val RUNTIME_ETC_DIRS = setOf("fonts")

        /** Pure except for materializing dir/symlink/file/bind-mountpoint ops under the host rootfs. */
        fun buildBwrapSpec(
            paths: GuestPaths,
            req: BwrapRequest,
            baseBinds: List<Pair<String, String>> = emptyList(),
        ): GuestSpec {
            val map = GuestHostMap(paths, baseBinds)
            val binds = mutableListOf<Pair<String, String>>() // host -> guest
            // the install leaves the /run/lodos mount point mode 000: tawcroot's symlink walk (flatpak socket symlinks
            // /run/flatpak/{wayland-0,bus} -> /run/lodos/...) then fails EACCES before the bind route applies
            File(paths.rootfsDir, "run/lodos").takeIf { it.isDirectory }?.let { chmod(it.path, 0x1c0) } // 0700
            val ldDirs = linkedSetOf<String>() // flatpak's ld.so.conf lines (its /etc/ld.so.cache bind is skipped below)
            var wayland: String? = null // flatpak's wayland socket; the guest default WAYLAND_DISPLAY=wayland-0 would miss it
            var cacheSrc: String? = null // host path of the app's generated ld.so.cache (bind to /etc/ld.so.cache)
            val usrSrc = req.ops.firstOrNull { it.optString("t") == "bind" && it.optString("dest") == "/usr" }?.optString("src")
            val etcFromRuntime = linkedMapOf<String, String>() // /etc/<name> -> host path of the runtime's /usr/etc/<name>
            // flatpak merges extension files (GL.default's EGL vendor json, Vulkan ICDs, dri drivers) with --dir/--symlink
            // under the runtime's /usr (e.g. /usr/lib/<arch>/GL/glvnd/egl_vendor.d). The runtime is a read-only bind here,
            // so those ops go to a per-sandbox overlay dir that is bound at the highest ancestor the runtime lacks.
            val overlayOps = req.ops.filter { it.optString("t") in setOf("dir", "symlink") }
                .joinToString("\n") { it.optString("t") + " " + it.optString("dest") + " " + it.optString("target") }
            val overlayRoot = File(paths.filesDir, "flatpak-overlay/" + Integer.toHexString(overlayOps.hashCode()))
            val overlayMounts = linkedSetOf<String>()
            fun imageRoute(dest: String): Pair<String, String>? = binds
                .map { (h, g) -> h to g.removeSuffix(":ro") }
                .filter { (_, g) -> (g == "/usr" || g == "/app" || g.startsWith("/usr/") || g.startsWith("/app/")) && dest.startsWith("$g/") }
                .maxByOrNull { it.second.length }
            fun overlayPath(dest: String): File? {
                val (host, g) = imageRoute(dest) ?: return null
                // highest ancestor below the bind that the image does not have (or has only as an empty dir)
                var mount: String? = null
                var a = dest.substringBeforeLast('/')
                while (a.length > g.length) {
                    val inImage = File(host + a.removePrefix(g))
                    if (inImage.exists() && !(inImage.isDirectory && inImage.list().isNullOrEmpty())) break
                    mount = a
                    a = a.substringBeforeLast('/')
                }
                mount ?: return null
                overlayMounts += mount
                return File(overlayRoot, dest.trimStart('/'))
            }
            for (op in req.ops) {
                // The sandbox shares the guest rootfs (no private root), so ops that would rewrite the guest's own
                // /etc (passwd, hosts, resolv.conf, ld.so.conf as symlinks/files/copies) are skipped: flatpak runs
                // with the guest /etc. shortcut: no per-app /etc and no /.flatpak-info, upgrade = private sandbox root.
                val dst = op.optString("dest")
                // flatpak binds the runtime's /usr/etc/<dir> over /etc/<dir>. The guest's Debian /etc/fonts conf.d links point
                // into /usr/share/fontconfig, absent in the runtime -> no sans/serif/mono aliases. Bind the runtime's copy below.
                val etcName = dst.removePrefix("/etc/")
                if (op.optString("t") == "bind" && usrSrc != null && etcName in RUNTIME_ETC_DIRS &&
                    op.optString("src") == "$usrSrc/etc/$etcName") etcFromRuntime[etcName] = map.host(op.optString("src"))
                if (op.optString("t") == "bind" && dst == "/run/flatpak/wayland-0") wayland = dst
                if (op.optString("t") == "bind" && dst == "/etc/ld.so.cache") cacheSrc = map.host(op.optString("src"))
                if (op.optString("t") == "file" && (dst == "/etc/ld.so.conf" || dst.startsWith("/run/flatpak/ld.so.conf.d/"))) {
                    String(Base64.getDecoder().decode(op.optString("data"))).lineSequence().map { it.trim() }
                        .filter { it.startsWith("/") }.forEach { ldDirs += it }
                }
                if (dst == "/etc" || dst.startsWith("/etc/") || dst == "/.flatpak-info" || dst.startsWith("/run/host")) continue
                when (val t = op.optString("t")) {
                    "bind" -> {
                        // nested sandbox (Bazaar's flatpak applying extra data) names paths through its own aliases
                        // (~/.var/app/<id>/data/flatpak -> ~/.local/share/flatpak); tawcroot cannot bind through a guest symlink
                        val src = map.resolveLinks(op.optString("src"))
                        val dest = op.optString("dest")
                        if (src == "/" && dest == "/") continue
                        // flatpak's system-bus proxy socket: the sandbox shares the guest /run, so linking it would replace the
                        // guest's real system bus socket (lodos-init dbus.service) with a proxy that has no upstream ->
                        // "Connection reset by peer" for every app (Bazaar NULL-derefs in malcontent). Apps use the real bus.
                        if (dest == "/run/dbus/system_bus_socket") continue
                        // tawcroot hardlink-store object (flatpak resolved a guest /etc file through /proc/self/fd):
                        // the sandbox shares the guest rootfs, so the file is already there; also saves -b slots.
                        if (src.startsWith("${paths.filesDir}/tawcroot/")) continue
                        // flatpak's per-app /tmp (run/.flatpak/<app>/tmp) as a bind: tawcroot sends hardlinks under a bind to
                        // the v1 symlink fallback (gpg dotlock fails). shortcut: sandbox shares the guest /tmp, no per-app /tmp.
                        if (dest == "/tmp") continue
                        val hostSrc = map.host(src)
                        if (op.optBoolean("try") && !File(hostSrc).exists()) continue
                        // the source already sits at that path in the guest tree (the X11 socket):
                        // nothing to bind, and a symlink would point at itself and kill the socket
                        if (File(hostSrc).canonicalPath == File(map.rootfsPath(dest)).canonicalPath) continue
                        // tawcroot binds directories only; a socket (wayland/dbus proxy) becomes a symlink to its guest path
                        val hf = File(hostSrc)
                        if (hf.exists() && !hf.isDirectory && !hf.isFile) {
                            val link = Paths.get(map.rootfsPath(dest))
                            link.parent?.let { Files.createDirectories(it) }
                            Files.deleteIfExists(link)
                            // flatpak's wayland-security-context socket is never serviced by our compositor (connect
                            // succeeds, no reply -> "Failed to open display"): point at the session's own socket instead
                            Files.createSymbolicLink(link, Paths.get(socketLinkTarget(dest, src)))
                            continue
                        }
                        if (File(hostSrc).canonicalPath == File(map.host(dest)).canonicalPath) continue
                        // :ro = tawcroot resolves hardlink-token symlinks inside this bind (ostree runtimes/apps)
                        // ...unless flatpak asked for a rw bind (apply_extra unpacks into a rw /app/extra)
                        val inImage = dest == "/usr" || dest == "/app" || dest.startsWith("/usr/") || dest.startsWith("/app/")
                        val ro = inImage && op.optBoolean("ro", true)
                        if (!ro && hf.isDirectory) rehomeEscapingLinks(hf, dest, map)
                        // rw alias of a guest dir (flatpak maps the user install into the app data dir): tawcroot's bind breaks
                        // dirfd lookups of hardlinked repo objects (ENOENT in ostree). The sandbox shares the rootfs, so a symlink
                        // to the guest source is enough. shortcut: only for absent rw dests (existing guest dirs keep the bind); upgrade = private sandbox root.
                        val destPath = Paths.get(map.rootfsPath(dest))
                        if (!inImage && hostSrc.startsWith("${paths.rootfsDir}/") && File(hostSrc).isDirectory &&
                            !Files.exists(destPath, LinkOption.NOFOLLOW_LINKS)) {
                            destPath.parent?.let { Files.createDirectories(it) }
                            Files.createSymbolicLink(destPath, Paths.get(src))
                            continue
                        }
                        // proot needs the bind mount point to exist inside the rootfs
                        val mount = File(map.rootfsPath(dest))
                        if (!Files.exists(mount.toPath(), LinkOption.NOFOLLOW_LINKS)) {
                            mount.parentFile?.mkdirs()
                            if (File(hostSrc).isDirectory) mount.mkdirs() else mount.createNewFile()
                        }
                        binds += hostSrc to if (ro) "$dest:ro" else dest
                    }
                    "dev", "proc" -> Unit // the guest's own /dev and /proc (GuestLaunch binds) are enough
                    "dir" -> {
                        val target = overlayPath(op.optString("dest")) ?: File(map.host(op.optString("dest")))
                        target.mkdirs()
                        chmod(target.path, op.optInt("perms", 0x1ed)) // 0755
                    }
                    "symlink" -> {
                        val link = (overlayPath(op.optString("dest")) ?: File(map.host(op.optString("dest")))).toPath()
                        link.parent?.let { Files.createDirectories(it) } ?: throw IllegalArgumentException("invalid symlink")
                        require(!Files.isDirectory(link, LinkOption.NOFOLLOW_LINKS)) { "symlink destination is a directory" }
                        Files.deleteIfExists(link)
                        Files.createSymbolicLink(link, Paths.get(op.optString("target")))
                    }
                    "file" -> {
                        val target = Paths.get(map.host(op.optString("dest")))
                        target.parent?.let { Files.createDirectories(it) }
                        Files.write(target, Base64.getDecoder().decode(op.optString("data")))
                        chmod(target.toString(), op.optInt("perms", 0x180)) // 0600
                    }
                    else -> throw IllegalArgumentException("unsupported operation: $t")
                }
            }
            overlayMounts.filter { m -> overlayMounts.none { o -> o != m && m.startsWith("$o/") } }.forEach { m ->
                val src = File(overlayRoot, m.trimStart('/')).apply { mkdirs() }
                binds += src.absolutePath to "$m:ro"
            }
            // shortcut: only the RUNTIME_ETC_DIRS allowlist is bound from the runtime's /usr/etc; other /etc links stay guest.
            // upgrade = private sandbox /etc per app (flatpak's own composition).
            for ((name, rt) in etcFromRuntime) {
                if (!File(rt).isDirectory) continue
                File(map.rootfsPath("/etc/$name")).mkdirs()
                binds += rt to "/etc/$name:ro"
            }
            // shortcut: ld.so.conf dirs are remembered next to the generated cache (<checksum>.dirs) by the ldconfig
            // request and replayed as LD_LIBRARY_PATH on app runs; upgrade = private /etc per sandbox.
            val ldc = req.argv.indexOf("-C").takeIf { req.argv[0] == "ldconfig" && it >= 0 }?.let { req.argv.getOrNull(it + 1) }
            val ldHost = binds.firstOrNull { it.second == "/run/ld-so-cache-dir" }?.first
            if (ldc != null && ldHost != null && ldDirs.isNotEmpty()) {
                File(ldHost, ldc.substringAfterLast('/').substringBefore('.') + ".dirs").writeText(ldDirs.joinToString("\n"))
            }
            cacheSrc?.let { c ->
                if (ldDirs.isEmpty()) ldDirs += File("$c.dirs").takeIf { it.isFile }?.readLines() ?: listOf("/app/lib")
            }
            // Desktop/app identity (uid 1000, fast fstat ON), same as Flatpak-launched apps.
            // tawcroot (not proot): ostree deploys hold hardlinks emulated as token symlinks proot cannot follow.
            // tawcroot has no -w, so a non-root cwd goes through `env -C`.
            val cmd = if (req.cwd == "/") req.argv else listOf("/usr/bin/env", "-C", req.cwd) + req.argv
            val sandboxed = usrSrc != null
            // the user's GPU choice reaches the sandbox env; let GuestLaunch apply the same plan (panvk dir bind + ICD env)
            val gpuSettings = if (sandboxed) req.env.filterKeys { it == "LODOS_GPU_DRIVER" } else emptyMap()
            val panvk = File(paths.filesDir, "gpu/panvk")
            if (sandboxed && gpuSettings["LODOS_GPU_DRIVER"] == "panvk") ensurePanvkSandboxDeps(paths, panvk)
            // the app's own LD_LIBRARY_PATH first, then the ld.so.conf dirs (GL extension libs: libEGL_mesa) that a real
            // sandbox gets from its private ld.so.cache, then panvk's dir (libdisplay-info.so.2, absent in runtimes)
            // The runtime's own Mesa shows empty windows here (no render node), so apps get ours, already visible under /opt.
            val ownMesa = gpuSettings["LODOS_GPU_DRIVER"] == "panvk" && File(paths.rootfsDir, "opt/mesa-lodos/lib/libEGL.so.1").isFile &&
                runtimeRunsOurMesa(usrSrc.orEmpty())
            val ldPath = (
                listOfNotNull("/opt/mesa-lodos/lib".takeIf { ownMesa }) +
                req.env["LD_LIBRARY_PATH"].orEmpty().split(':').filter { it.isNotEmpty() } + ldDirs +
                    listOfNotNull(org.lodos.app.device.GuestGpuEnv.PANVK_GUEST_DIR.takeIf { gpuSettings["LODOS_GPU_DRIVER"] == "panvk" })
                ).distinct().joinToString(":")
            val sandboxEnv = if (!sandboxed) emptyMap() else mapOf(
                // Chromium/Electron (zypak) spawn children through the Flatpak portal, which cannot identify our
                // sandboxes (no /.flatpak-info) -> no renderer, no window. Mimic strategy forks them itself.
                "ZYPAK_ZYGOTE_STRATEGY_SPAWN" to "0",
            )
            return GuestLaunch.appSpec(
                paths = paths,
                cmd = cmd,
                settingsEnv = gpuSettings,
                // no private /etc/ld.so.cache (guest /etc is shared): LD_LIBRARY_PATH carries /app/lib + extension dirs
                // LIBGL_DRIVERS_PATH points at the guest's own Mesa build: wrong ABI for the runtime's libEGL
                extraEnv = (if (sandboxed) req.env - "LIBGL_DRIVERS_PATH" else req.env) + sandboxEnv +
                    (if (ldPath.isNotEmpty() && sandboxed) mapOf("LD_LIBRARY_PATH" to ldPath) else emptyMap()) +
                    // sandbox /usr is the runtime: point nested flatpak (Bazaar applying extra data) at the shim copy in shared /etc
                    (if (req.env.containsKey("FLATPAK_BWRAP")) mapOf("FLATPAK_BWRAP" to SANDBOX_SHIM) else emptyMap()) +
                    (if (sandboxed || ldDirs.isEmpty() || !req.env["LD_LIBRARY_PATH"].isNullOrEmpty()) emptyMap() else mapOf("LD_LIBRARY_PATH" to ldDirs.joinToString(":"))) +
                    (wayland?.let { mapOf("WAYLAND_DISPLAY" to it) } ?: emptyMap()) +
                    // T667: an X11 flatpak app gets no DISPLAY (flatpak only forwards the session's
                    // DISPLAY when the socket lives in its runtime dir) -> point it at the guest's Xwayland
                    (guestXDisplay(paths.rootfsDir)?.let { if (!req.env.containsKey("DISPLAY")) mapOf("DISPLAY" to it) else emptyMap() } ?: emptyMap()),
                extraBinds = baseBinds + binds,
                workDir = req.cwd,
            ).copy(runner = GuestRunner.TAWCROOT)
        }

        /** Our Mesa needs glibc 2.38: Freedesktop runtime 23.08 and what is built on it. [usrSrc] = .../runtime/<id>/<arch>/<branch>/<commit>/files */
        internal fun runtimeRunsOurMesa(usrSrc: String): Boolean {
            val (id, branch) = Regex("/runtime/([^/]+)/[^/]+/([^/]+)/").find(usrSrc)?.destructured ?: return false
            val v = branch.substringAfterLast('-').split('.').mapNotNull { it.toIntOrNull() }.let { (it.getOrNull(0) ?: 0) * 100 + (it.getOrNull(1) ?: 0) }
            return when {
                id.startsWith("org.freedesktop.") -> v >= 2308
                id.startsWith("org.gnome.") -> v >= 4500
                id.startsWith("org.kde.") -> if ('-' in branch) v >= 2308 else v >= 606
                else -> false
            }
        }

        /** Copies the guest's libdisplay-info.so.2 (panvk dependency missing from flatpak runtimes) next to the driver. */
        internal fun ensurePanvkSandboxDeps(paths: GuestPaths, panvk: File) {
            val dst = File(panvk, "libdisplay-info.so.2")
            if (dst.isFile || !panvk.isDirectory) return
            runCatching {
                val src = File(paths.rootfsDir, "usr/lib/aarch64-linux-gnu/libdisplay-info.so.2").toPath()
                Files.copy(src, dst.toPath()) // follows the guest's relative .so.2 -> .so.0.2.0 link
                dst.setReadable(true, false)
            }.onFailure { Log.w(TAG, "libdisplay-info copy for sandbox GPU failed", it) }
        }

        /**
         * tawcroot follows a symlink inside a bind on the host side, so `..` past the bind root misses the guest tree.
         * flatpak's per-app XDG_RUNTIME_DIR (bound at /run/user/<uid>) holds `app -> ../../flatpak/app` etc.: point those
         * at the host path of their guest target. shortcut: top-level links only; tawcroot fix if deeper ones show up.
         */
        internal fun rehomeEscapingLinks(dir: File, dest: String, map: GuestHostMap) {
            dir.listFiles()?.forEach { f ->
                val p = f.toPath()
                if (!Files.isSymbolicLink(p)) return@forEach
                val t = Files.readSymbolicLink(p).toString()
                if (!t.startsWith("../")) return@forEach
                val guest = Paths.get(dest, f.name).parent.resolve(t).normalize().toString()
                if (guest == dest || guest.startsWith("$dest/")) return@forEach
                runCatching { Files.delete(p); Files.createSymbolicLink(p, Paths.get(map.host(guest))) }
            }
        }

        internal fun socketLinkTarget(dest: String, src: String) =
            if (dest == "/run/flatpak/wayland-0") "${GuestLaunch.GUEST_RUN}/wayland-0" else src

        /** The guest's Xwayland display (":0"), taken from the X sockets in the guest /tmp. */
        internal fun guestXDisplay(rootfsDir: String): String? {
            val dir = File(rootfsDir, "tmp/.X11-unix")
            val sock = dir.listFiles()?.filter { it.name.startsWith("X") && it.name.drop(1).all { c -> c.isDigit() } }
                ?.minByOrNull { it.name.drop(1).toInt() } ?: return null
            return ":" + sock.name.drop(1)
        }

        private fun chmod(path: String, mode: Int) {
            val all = PosixFilePermission.values() // OWNER_READ .. OTHERS_EXECUTE, high bit first
            val bits = all.filterIndexed { i, _ -> mode and (1 shl (8 - i)) != 0 }.toSet()
            Files.setPosixFilePermissions(Paths.get(path), bits)
        }
    }

    @Volatile private var server: LocalServerSocket? = null
    @Volatile private var boundSocket: LocalSocket? = null
    @Volatile private var closed = false
    private val activePids: MutableSet<Int> = Collections.newSetFromMap(ConcurrentHashMap())

    fun start() {
        if (server != null) return
        socketFile.parentFile?.mkdirs()
        socketFile.delete()
        val bound = LocalSocket()
        bound.bind(LocalSocketAddress(socketFile.absolutePath, LocalSocketAddress.Namespace.FILESYSTEM))
        runCatching { Os.chmod(socketFile.absolutePath, 0x180) } // 0600 (same app uid)
        val srv = LocalServerSocket(bound.fileDescriptor)
        closed = false
        boundSocket = bound
        server = srv
        Thread({ acceptLoop(srv) }, "lodos-bwrap-spawner").apply { isDaemon = true }.start()
    }

    fun close() {
        closed = true
        server?.let { runCatching { it.close() } }
        server = null
        boundSocket?.let { runCatching { it.close() } }
        boundSocket = null
        socketFile.delete()
        for (pid in activePids.toList()) runCatching { RootExecNative.killProcessGroup(pid, SIGTERM) }
    }

    private fun acceptLoop(srv: LocalServerSocket) {
        while (!closed) {
            val client = try {
                srv.accept()
            } catch (e: IOException) {
                if (!closed) Log.w(TAG, "acceptLoop exited: ${e.message}")
                break
            }
            Thread({ handleClient(client) }, "lodos-bwrap-spawner-req").apply { isDaemon = true }.start()
        }
    }

    private fun handleClient(client: LocalSocket) {
        var fds: Array<FileDescriptor>? = null
        try {
            val rd = Reader(client)
            val size = ByteBuffer.wrap(rd.exact(4)).int
            require(size in 0..MAX_REQUEST_BYTES) { "request too large" }
            val req = BwrapRequest.parse(String(rd.exact(size), Charsets.UTF_8))
            rd.readStdioFds()
            val got = rd.fds
            if (got == null || got.size != 3) throw IllegalArgumentException("expected stdin/stdout/stderr descriptors")
            fds = got

            val spec = buildBwrapSpec(pathsProvider(), req, extraBindsProvider())
            val argv = GuestLaunch.buildArgv(spec).toTypedArray()
            val envp = GuestLaunch.buildEnv(spec).map { "${it.key}=${it.value}" }.toTypedArray()
            Log.i(TAG, "spawn argc=${argv.size} ops=${req.ops.size}")

            val pid = spawnOwningFds(argv, envp, got)
            fds = null // closed inside spawnOwningFds
            if (pid <= 0) throw IllegalStateException("spawn failed rc=$pid")
            activePids.add(pid)
            val code = try {
                RootExecNative.waitPid(pid)
            } finally {
                activePids.remove(pid)
            }
            reply(client, code)
        } catch (t: Throwable) {
            Log.w(TAG, "bwrap request failed: ${t.message}")
            reply(client, 1)
        } finally {
            fds?.forEach { fd -> runCatching { Os.close(fd) } }
            runCatching { client.close() }
        }
    }

    private fun reply(client: LocalSocket, code: Int) {
        runCatching {
            client.outputStream.write(ByteBuffer.allocate(4).putInt(code).array())
            client.outputStream.flush()
        }
    }

    /** Dups fds for the child and always closes the originals. */
    private fun spawnOwningFds(argv: Array<String>, envp: Array<String>, fds: Array<FileDescriptor>): Int {
        val pfds = arrayOfNulls<ParcelFileDescriptor>(3)
        try {
            for (i in 0 until 3) pfds[i] = ParcelFileDescriptor.dup(fds[i])
            return RootExecNative.spawnWithStdio(argv, envp, pfds[0]!!.fd, pfds[1]!!.fd, pfds[2]!!.fd)
        } finally {
            pfds.forEach { runCatching { it?.close() } }
            fds.forEach { runCatching { Os.close(it) } }
        }
    }

    /** Reads exact byte counts; SCM_RIGHTS fds arrive with the read that consumes their bytes. */
    private class Reader(private val client: LocalSocket) {
        private val input = client.inputStream
        var fds: Array<FileDescriptor>? = null
            private set

        fun exact(n: Int): ByteArray {
            val out = ByteArray(n)
            var off = 0
            while (off < n) {
                val r = input.read(out, off, n - off)
                if (r < 0) throw IOException("short request")
                capture()
                off += r
            }
            return out
        }

        /** One read, like the spawner's recvmsg(16): the stdio marker carries the 3 fds. */
        fun readStdioFds() {
            val buf = ByteArray(16)
            if (input.read(buf) < 0) throw IOException("missing stdio descriptors")
            capture()
        }

        private fun capture() {
            if (fds == null) {
                client.ancillaryFileDescriptors?.takeIf { it.isNotEmpty() }?.let { fds = it }
            }
        }
    }
}

/** Parsed and type-checked bwrap request (trust boundary: any violation throws IllegalArgumentException). */
data class BwrapRequest(
    val argv: List<String>,
    val env: Map<String, String>,
    val cwd: String,
    val ops: List<JSONObject>,
) {
    companion object {
        fun parse(json: String): BwrapRequest {
            val o = JSONObject(json)
            val argvArr = o.optJSONArray("argv") ?: throw IllegalArgumentException("invalid argv")
            val argv = (0 until argvArr.length()).map { argvArr.opt(it) as? String ?: throw IllegalArgumentException("invalid argv") }
            require(argv.isNotEmpty()) { "invalid argv" }
            val cwd = if (o.has("cwd")) o.opt("cwd") as? String else "/"
            require(cwd != null && cwd.startsWith("/") && '\u0000' !in cwd) { "invalid cwd" }
            val envObj = if (o.has("env")) o.optJSONObject("env") ?: throw IllegalArgumentException("invalid environment") else JSONObject()
            val env = envObj.keys().asSequence().mapNotNull { k ->
                val v = envObj.opt(k) as? String
                if (k.isNotEmpty() && '=' !in k && v != null) k to v else null
            }.toMap()
            val opsArr: JSONArray = o.optJSONArray("ops") ?: JSONArray()
            val ops = (0 until opsArr.length()).map { opsArr.optJSONObject(it) ?: throw IllegalArgumentException("invalid op") }
            return BwrapRequest(argv, env, cwd, ops)
        }
    }
}

/**
 * Guest path -> host path. Standard GuestLaunch binds map to their host source (longest guest
 * prefix wins); everything else is under the host rootfs. `..` segments are rejected and the
 * normalized rootfs result must stay inside rootfs.
 */
internal class GuestHostMap(private val paths: GuestPaths, extraBinds: List<Pair<String, String>>) {
    private val binds: List<Pair<String, String>> = (
        listOf(
            "/dev/shm" to (paths.shmDir ?: paths.tmpDir),
            "/dev" to "/dev",
            "/proc" to "/proc",
            "/sys" to "/sys",
            GuestLaunch.GUEST_RUN to paths.runDir,
            "/tmp/gamepad_shm" to File(paths.filesDir, "gamepad_shm").absolutePath,
        ) + listOfNotNull(paths.sdcard?.let { "/sdcard" to it }) + extraBinds.map { (h, g) -> g to h }
        ).sortedByDescending { it.first.length }

    fun host(guest: String): String {
        val g = checkGuest(guest)
        val hit = binds.firstOrNull { (gp, _) -> g == gp || g.startsWith("$gp/") }
            ?: return rootfsPath(g)
        return hit.second + g.substring(hit.first.length)
    }

    /** Follow absolute guest symlinks in [guest] that live in the rootfs (bind-routed prefixes are left alone). */
    fun resolveLinks(guest: String): String {
        var g = checkGuest(guest)
        repeat(40) {
            val parts = g.split('/').filter { it.isNotEmpty() }
            var hop: String? = null
            for (i in 1..parts.size) {
                val prefix = "/" + parts.take(i).joinToString("/")
                if (binds.any { (gp, _) -> prefix == gp || prefix.startsWith("$gp/") }) return g
                val p = Paths.get(rootfsPath(prefix))
                if (!Files.isSymbolicLink(p)) continue
                val t = Files.readSymbolicLink(p).toString()
                // shortcut: relative links (incl. tawcroot hardlink tokens) stay as they are
                if (!t.startsWith("/")) return g
                hop = Paths.get(t, *parts.drop(i).toTypedArray()).normalize().toString()
                break
            }
            g = checkGuest(hop ?: return g)
        }
        return g
    }

    /** Host path under rootfs, ignoring bind mappings (proot mount points live in the rootfs). */
    fun rootfsPath(guest: String): String {
        val root = File(paths.rootfsDir).toPath().normalize()
        val target = File(paths.rootfsDir, checkGuest(guest).trimStart('/')).toPath().normalize()
        require(target.startsWith(root)) { "guest path escapes rootfs" }
        return target.toString()
    }

    private fun checkGuest(p: String): String {
        require(p.startsWith("/") && '\u0000' !in p) { "invalid guest path" }
        require(p.split('/').none { it == ".." }) { "guest path escapes rootfs" }
        return p.trimEnd('/').ifEmpty { "/" }
    }
}
