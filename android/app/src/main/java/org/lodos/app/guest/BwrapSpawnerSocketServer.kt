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
        const val MAX_REQUEST_BYTES = 4 * 1024 * 1024
        private const val SIGTERM = 15

        /** Pure except for materializing dir/symlink/file/bind-mountpoint ops under the host rootfs. */
        fun buildBwrapSpec(
            paths: GuestPaths,
            req: BwrapRequest,
            baseBinds: List<Pair<String, String>> = emptyList(),
        ): GuestSpec {
            val map = GuestHostMap(paths, baseBinds)
            val binds = mutableListOf<Pair<String, String>>() // host -> guest
            for (op in req.ops) {
                when (val t = op.optString("t")) {
                    "bind" -> {
                        val src = op.optString("src")
                        val dest = op.optString("dest")
                        if (src == "/" && dest == "/") continue
                        val hostSrc = map.host(src)
                        if (op.optBoolean("try") && !File(hostSrc).exists()) continue
                        if (File(hostSrc).canonicalPath == File(map.host(dest)).canonicalPath) continue
                        // proot needs the bind mount point to exist inside the rootfs
                        val mount = File(map.rootfsPath(dest))
                        if (!Files.exists(mount.toPath(), LinkOption.NOFOLLOW_LINKS)) {
                            mount.parentFile?.mkdirs()
                            if (File(hostSrc).isDirectory) mount.mkdirs() else mount.createNewFile()
                        }
                        // :ro = tawcroot resolves hardlink-token symlinks inside this bind (ostree runtimes/apps)
                        binds += hostSrc to if (dest == "/usr" || dest == "/app" || dest.startsWith("/usr/") || dest.startsWith("/app/")) "$dest:ro" else dest
                    }
                    "dev", "proc" -> Unit // the guest's own /dev and /proc (GuestLaunch binds) are enough
                    "dir" -> {
                        val target = File(map.host(op.optString("dest")))
                        target.mkdirs()
                        chmod(target.path, op.optInt("perms", 0x1ed)) // 0755
                    }
                    "symlink" -> {
                        val link = Paths.get(map.host(op.optString("dest")))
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
            // Desktop/app identity (uid 1000, fast fstat ON), same as Flatpak-launched apps.
            // tawcroot (not proot): ostree deploys hold hardlinks emulated as token symlinks proot cannot follow.
            // tawcroot has no -w, so a non-root cwd goes through `env -C`.
            val cmd = if (req.cwd == "/") req.argv else listOf("/usr/bin/env", "-C", req.cwd) + req.argv
            return GuestLaunch.appSpec(
                paths = paths,
                cmd = cmd,
                extraEnv = req.env,
                extraBinds = baseBinds + binds,
                workDir = req.cwd,
            ).copy(runner = GuestRunner.TAWCROOT)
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
            Log.i(TAG, "DBG cmd=${req.argv.take(8)} cwd=${req.cwd} binds=${spec.extraBinds.filter { it.second.contains("ld-so") || it.second.startsWith("/run") }}")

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
