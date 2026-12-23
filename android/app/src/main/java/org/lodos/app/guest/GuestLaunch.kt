// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

import java.io.File
import org.lodos.app.lite.LiteMode
import org.lodos.app.lite.LiteProfile

/** Host-side paths (absolute). shmDir defaults to tmpDir; sdcard=null -> no /sdcard bind. */
data class GuestPaths(
    val nativeLibDir: String,
    val filesDir: String,
    val rootfsDir: String,
    val runDir: String,
    val tmpDir: String,
    val sdcard: String? = null,
    val shmDir: String? = null,
)

/** Guest identity mapped by proot (`-0` for fake root, `-i uid:gid` for non-root user). */
data class GuestIdentity(
    val uid: Int,
    val gid: Int,
    val user: String,
    val home: String,
) {
    val isRoot: Boolean get() = uid == 0 && gid == 0

    fun prootArgs(): List<String> = if (isRoot) listOf("-0") else listOf("-i", "$uid:$gid")

    companion object {
        val ROOT = GuestIdentity(uid = 0, gid = 0, user = "root", home = "/root")
        val LODOS = GuestIdentity(uid = 1000, gid = 1000, user = "lodos", home = "/home/lodos")
    }
}

data class GuestSpec(
    val paths: GuestPaths,
    val cmd: List<String> = emptyList(),
    val lite: LiteProfile? = null,
    val settingsEnv: Map<String, String> = emptyMap(),
    val extraEnv: Map<String, String> = emptyMap(),
    /** host -> guest */
    val extraBinds: List<Pair<String, String>> = emptyList(),
    val waylandDisplay: String = "wayland-0",
    val workDir: String? = null,
    /** T048: true -> guest command is /sbin/lodos-init (PID1 of the guest tree); [cmd] ignored. */
    val lodosInit: Boolean = false,
    /** Arguments for /sbin/lodos-init, used by managed desktop sessions. */
    val lodosInitArgs: List<String> = emptyList(),
    /** Optional device-presence override for deterministic callers/tests; null probes the host device. */
    val kgslPresent: Boolean? = null,
    val turnipPresent: Boolean? = null,
    /** Optional /dev/mali0 presence override (T183); null probes the host device. */
    val maliPresent: Boolean? = null,
    /** Fast fstat mode (PROOT_FAST_FSTAT=1): default ON for desktop/app sessions, forced OFF for apt/dpkg/setup. */
    val prootFastFstat: Boolean = false,
    /** Guest user identity: ROOT (`-0`) for apt/dpkg/setup; LODOS (`-i 1000:1000`) for desktop/app sessions. */
    val identity: GuestIdentity = GuestIdentity.ROOT,
    /** Guest execution backend; package manager and setup commands always use proot. */
    val runner: GuestRunner = GuestRunner.PROOT,
)

enum class GuestRunner { PROOT, TAWCROOT }

/** Pure builder for the app-uid proot guest command (T046). No process spawn here. */
object GuestLaunch {
    const val PROOT = "libproot.so"
    const val TAWCROOT = "libtawcroot.so"
    const val LOADER = "libproot_loader.so"
    const val GUEST_RUN = "/run/lodos"
    /** Private session bus socket, created by the lodos-sessbus unit; never the Android host bus. */
    const val GUEST_SESSION_BUS = "$GUEST_RUN/session_bus"
    const val GUEST_SESSION_BUS_ADDRESS = "unix:path=$GUEST_SESSION_BUS"
    const val GUEST_AUDIO_SOCKET = "$GUEST_RUN/audio.sock"
    const val GUEST_PULSE_SOCKET = "$GUEST_RUN/pulse/native.sock"
    const val LODOS_INIT = "/sbin/lodos-init"
    const val GUEST_PATH = "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
    const val PROOT_FAST_FSTAT_ENV = "PROOT_FAST_FSTAT"
    const val GUEST_USER = "lodos"
    const val GUEST_UID = 1000
    const val GUEST_GID = 1000
    const val GUEST_HOME = "/home/lodos"
    const val GUEST_HOSTNAME = "lodos"

    private val PKG_BINS = setOf("apt", "apt-get", "apt-cache", "dpkg", "dpkg-deb", "dpkg-query")
    private val SHELL_BINS = setOf("sh", "bash", "dash")
    private val SHELL_PKG_REGEX = Regex("""(^|[\s;&|(])(apt-get|apt|dpkg)(\s|$)""")

    /** Builder for guest desktop/app processes: uid/gid 1000 (`-i 1000:1000`) and fast fstat ON by default. */
    fun appSpec(
        paths: GuestPaths,
        cmd: List<String>,
        lite: LiteProfile? = null,
        settingsEnv: Map<String, String> = emptyMap(),
        extraEnv: Map<String, String> = emptyMap(),
        extraBinds: List<Pair<String, String>> = emptyList(),
        waylandDisplay: String = "wayland-0",
        workDir: String? = null,
        prootFastFstat: Boolean = true,
    ): GuestSpec = GuestSpec(
        paths = paths,
        cmd = cmd,
        lite = lite,
        settingsEnv = settingsEnv,
        extraEnv = extraEnv,
        extraBinds = extraBinds,
        waylandDisplay = waylandDisplay,
        workDir = workDir,
        prootFastFstat = prootFastFstat,
        identity = GuestIdentity.LODOS,
    )

    /** Builder for apt/dpkg/setup/rootfs commands: fake root (`-0`) and fast fstat forced OFF. */
    fun setupSpec(
        paths: GuestPaths,
        cmd: List<String>,
        extraEnv: Map<String, String> = emptyMap(),
        extraBinds: List<Pair<String, String>> = emptyList(),
        workDir: String = GuestIdentity.ROOT.home,
    ): GuestSpec = GuestSpec(
        paths = paths,
        cmd = cmd,
        extraEnv = extraEnv,
        extraBinds = extraBinds,
        workDir = workDir,
        prootFastFstat = false,
        identity = GuestIdentity.ROOT,
        runner = GuestRunner.PROOT,
    )

    /** Parse the future settings/property override. Unknown and absent values retain the safe default. */
    fun runnerFromProp(value: String?): GuestRunner =
        if (value.equals("tawcroot", ignoreCase = true)) GuestRunner.TAWCROOT else GuestRunner.PROOT

    fun effectiveRunner(spec: GuestSpec): GuestRunner =
        if (spec.runner == GuestRunner.TAWCROOT && !isPackageManagerCmd(effectiveCmd(spec))) GuestRunner.TAWCROOT
        else GuestRunner.PROOT

    fun isPackageManagerCmd(cmd: List<String>): Boolean {
        val bin = cmd.firstOrNull()?.substringAfterLast('/') ?: return false
        if (bin in PKG_BINS) return true
        if (bin in SHELL_BINS) {
            return cmd.drop(1).any { SHELL_PKG_REGEX.containsMatchIn(it) }
        }
        return false
    }

    /** Package manager commands always run as fake root (`-0`), never uid 1000. */
    fun effectiveIdentity(spec: GuestSpec): GuestIdentity =
        if (isPackageManagerCmd(effectiveCmd(spec))) GuestIdentity.ROOT else spec.identity

    /** Package manager commands always force PROOT_FAST_FSTAT off. */
    fun effectiveFastFstat(spec: GuestSpec): Boolean =
        spec.prootFastFstat && !isPackageManagerCmd(effectiveCmd(spec))

    fun effectiveWorkDir(spec: GuestSpec): String = spec.workDir ?: effectiveIdentity(spec).home

    fun validate(spec: GuestSpec) {
        val p = spec.paths
        val id = effectiveIdentity(spec)
        val all = listOfNotNull(p.nativeLibDir, p.filesDir, p.rootfsDir, p.runDir, p.tmpDir, p.sdcard, p.shmDir, id.home, effectiveWorkDir(spec)) +
            spec.extraBinds.flatMap { listOf(it.first, it.second) }
        all.forEach { require(it.startsWith("/")) { "relative path: '$it'" } }
        require(id.uid >= 0 && id.gid >= 0) { "invalid guest id: ${id.uid}:${id.gid}" }
        require(id.user.isNotBlank()) { "empty guest user" }
        require(File(p.rootfsDir).isDirectory) { "rootfs missing: ${p.rootfsDir}" }
        require(effectiveCmd(spec).isNotEmpty()) { "empty cmd" }
    }

    fun effectiveCmd(spec: GuestSpec): List<String> = if (spec.lodosInit) listOf(LODOS_INIT) + spec.lodosInitArgs else spec.cmd

    fun prootPath(p: GuestPaths) = "${p.nativeLibDir}/$PROOT"
    fun tawcrootPath(p: GuestPaths) = "${p.nativeLibDir}/$TAWCROOT"
    fun executablePath(spec: GuestSpec) = when (effectiveRunner(spec)) {
        GuestRunner.PROOT -> prootPath(spec.paths)
        GuestRunner.TAWCROOT -> tawcrootPath(spec.paths)
    }
    fun loaderPath(p: GuestPaths) = "${p.nativeLibDir}/$LOADER"

    /** Env for the proot process itself (host side). */
    fun hostEnv(spec: GuestSpec): Map<String, String> = linkedMapOf<String, String>().apply {
        if (effectiveRunner(spec) == GuestRunner.PROOT) {
            put("PROOT_LOADER", loaderPath(spec.paths))
            put("PROOT_TMP_DIR", spec.paths.tmpDir)
            if (effectiveFastFstat(spec)) put(PROOT_FAST_FSTAT_ENV, "1")
        }
        putAll(org.lodos.app.device.TurnipIcd.hostEnv(
            spec.paths.filesDir,
            spec.settingsEnv["LODOS_GPU_DRIVER"],
        ))
    }

    /** Clean guest env (passed via `env -i`); lite env merged, extraEnv wins. */
    fun guestEnv(spec: GuestSpec): Map<String, String> {
        val gpuPlan = guestGpuPlan(spec)
        val id = effectiveIdentity(spec)
        val e = linkedMapOf(
            "HOME" to id.home,
            "USER" to id.user,
            "LOGNAME" to id.user,
            "HOSTNAME" to GUEST_HOSTNAME,
            "PATH" to GUEST_PATH,
            "TERM" to "xterm",
            "LANG" to "C.UTF-8",
            "XDG_RUNTIME_DIR" to GUEST_RUN,
            "DBUS_SESSION_BUS_ADDRESS" to GUEST_SESSION_BUS_ADDRESS,
            "WAYLAND_DISPLAY" to spec.waylandDisplay,
            "PULSE_SERVER" to "unix:$GUEST_PULSE_SOCKET",
            "FLATPAK_BWRAP" to "/usr/local/bin/lodos-bwrap", // T462: DroidDeck shim -> host spawner
            // flatpak writes this into exported .desktop Exec lines; Bazaar's bundled flatpak would write /app/bin/flatpak
            // (absent outside its sandbox -> GIO hides the app from the grid)
            "FLATPAK_BINARY" to "/usr/bin/flatpak",
            // T630: flatpak runtimes' OpenSSL/libcurl look in /etc/pki (absent) -> Flathub TLS fails without this
            "SSL_CERT_FILE" to "/etc/ssl/certs/ca-certificates.crt",
            // T630: flatpak exports (app grid .desktop files) must be in the launcher's XDG data dirs
            "XDG_DATA_DIRS" to "${id.home}/.local/share/flatpak/exports/share:/var/lib/flatpak/exports/share:/usr/local/share:/usr/share",
        )
        spec.lite?.let { e.putAll(LiteMode.toGuestEnv(it)) }
        if (spec.lite != null) e["LODOS_GSETTINGS_OVERRIDE"] = "$GUEST_SCHEMA_DIR/99-lodos.gschema.override"
        e.putAll(spec.settingsEnv)
        e.putAll(spec.extraEnv)
        // TU_DEBUG is reserved for explicit developer tooling, and must not leak into guest Turnip.
        if (gpuPlan.binds.isNotEmpty()) e.remove("TU_DEBUG")
        e.putAll(gpuPlan.env)
        return e
    }

    private fun guestGpuPlan(spec: GuestSpec): org.lodos.app.device.GuestGpuPlan {
        val gpu = org.lodos.app.device.GuestGpuEnv
        val panvkDir = File(spec.paths.filesDir, "gpu/panvk")
        return gpu.plan(
            spec.settingsEnv["LODOS_GPU_DRIVER"],
            spec.kgslPresent ?: File(gpu.KGSL_DEVICE).exists(),
            maliPresent = spec.maliPresent ?: File(gpu.MALI_DEVICE).exists(),
            panvkDir = panvkDir.absolutePath,
            panvkIcdPresent = File(panvkDir, gpu.PANVK_ICD_JSON).isFile,
            panvkLibPresent = File(panvkDir, gpu.PANVK_LIB).isFile,
            turnipPresent = spec.turnipPresent
                ?: listOf(gpu.TURNIP_GUEST_LIB, gpu.TURNIP_GUEST_ICD).all { File(spec.paths.rootfsDir, it).isFile },
        )
    }

    /** hostEnv + guestEnv (guest keys never shadow PROOT_*). */
    fun buildEnv(spec: GuestSpec): Map<String, String> {
        validate(spec)
        return LinkedHashMap(guestEnv(spec)).apply {
            if (!effectiveFastFstat(spec)) remove(PROOT_FAST_FSTAT_ENV)
            putAll(hostEnv(spec))
        }
    }

    fun buildArgv(spec: GuestSpec): List<String> {
        validate(spec)
        val p = spec.paths
        val id = effectiveIdentity(spec)
        val runner = effectiveRunner(spec)
        val a = mutableListOf(executablePath(spec))
        if (runner == GuestRunner.PROOT) a += id.prootArgs()
        else if (!id.isRoot) a += listOf("-i", "${id.uid}:${id.gid}")
        a += listOf("-r", p.rootfsDir)
        if (runner == GuestRunner.PROOT) a += listOf("--link2symlink", "--sysvipc", "--kill-on-exit")
        val binds = mutableListOf(
            "/dev" to "/dev",
            (p.shmDir ?: p.tmpDir) to "/dev/shm",
            "/proc" to "/proc",
            "/sys" to "/sys",
            p.runDir to GUEST_RUN,
        )
        // GameNative evshim's protocol reads <EVSHIM_BASE_PATH>/gamepad_shm/gamepad.mem.
        val gamepadDir = File(p.filesDir, "gamepad_shm").apply { mkdirs() }
        binds += gamepadDir.absolutePath to "/tmp/gamepad_shm"
        // Android SELinux denies several /proc files and /sys/devices/system/cpu to apps; libgtop
        // (GNOME Console) aborts, btop/fastfetch/top fail. Bind static fakes like Termux proot-distro.
        val n = Runtime.getRuntime().availableProcessors().coerceAtLeast(1)
        val fakes = linkedMapOf(
            "/proc/stat" to buildString {
                append("cpu  1957 0 2877 93280 262 342 254 87 0 0\n")
                for (i in 0 until n) append("cpu$i 245 0 360 11660 33 43 32 11 0 0\n")
                append("intr 0\nctxt 0\nbtime 0\nprocesses 1\nprocs_running 1\nprocs_blocked 0\nsoftirq 0\n")
            },
            "/proc/loadavg" to "0.12 0.07 0.02 2/165 765\n",
            "/proc/uptime" to "7713.00 47000.00\n",
            "/proc/version" to "Linux version ${System.getProperty("os.version") ?: "6.1.0"} (lodos) #1 SMP PREEMPT\n",
            "/proc/vmstat" to "nr_free_pages 100000\npgpgin 0\npgpgout 0\npswpin 0\npswpout 0\n",
        )
        val fakeDir = File(p.filesDir, "fakeproc")
        if (runner == GuestRunner.PROOT) {
            fakes.forEach { (path, body) ->
                if (!runCatching { File(path).readBytes() }.isSuccess) runCatching {
                    val f = File(fakeDir, path.removePrefix("/").replace('/', '_'))
                    f.parentFile?.mkdirs(); f.writeText(body)
                    binds += f.absolutePath to path
                }
            }
        }
        // btop lists /sys/devices itself (denied on Android): bind a fake listing, then re-bind the
        // real readable children on top so GPU/sysfs lookups keep working.
        if (File("/sys/devices").list() == null) runCatching {
            val dev = File(fakeDir, "sys_devices")
            val kids = listOf("system", "platform", "virtual", "soc0", "armv8_pmuv3")
            kids.forEach { File(dev, it).mkdirs() }
            binds += dev.absolutePath to "/sys/devices"
            kids.filter { File("/sys/devices/$it").exists() }.forEach { binds += "/sys/devices/$it" to "/sys/devices/$it" }
        }
        if (File("/sys/devices/system/cpu").list() == null) runCatching {
            val cpu = File(fakeDir, "sys_cpu")
            for (i in 0 until n) File(cpu, "cpu$i").mkdirs()
            listOf("online", "possible", "present").forEach { File(cpu, it).writeText("0-${n - 1}\n") }
            binds += cpu.absolutePath to "/sys/devices/system/cpu"
        }
        p.sdcard?.let { binds += it to "/sdcard" }
        val gpuBinds = guestGpuPlan(spec).binds
        if (runner == GuestRunner.PROOT) {
            gpuBinds.forEach { device -> binds += device to device }
            spec.extraBinds.forEach { binds += it }
        } else {
            // tawcroot uses O_DIRECTORY for -b binds and shadows /proc/{stat,loadavg,uptime,version} in-process.
            gpuBinds.filterNot { it.startsWith("/dev/") }.forEach { specBind ->
                binds += if (':' in specBind) {
                    specBind.substringBefore(':') to specBind.substringAfter(':')
                } else specBind to specBind
            }
            val extraMapped = linkedSetOf<Pair<String, String>>()
            spec.extraBinds.forEach { (h, g) ->
                when {
                    g.startsWith("$GUEST_RUN/") && h.startsWith("${p.runDir}/") -> Unit
                    g == "/run/lodos-host/wayland-0" || g == "/run/lodos-host/ahb-wsi.sock" ->
                        extraMapped += (File(h).parent ?: "${p.filesDir}/display") to "/run/lodos-host"
                    File(h).isFile -> runCatching {
                        val dst = File(p.rootfsDir, g.removePrefix("/"))
                        dst.parentFile?.mkdirs()
                        if (dst.exists()) dst.delete()
                        File(h).copyTo(dst, overwrite = true)
                        dst.setReadable(true, false)
                        dst.setExecutable(true, false)
                    }
                    else -> extraMapped += h to g
                }
            }
            binds += extraMapped
        }
        spec.lite?.let { profile ->
            val body = LiteMode.toGsettings(profile).joinToString("\n", postfix = "\n")
            if (runner == GuestRunner.PROOT) {
                val override = File(p.filesDir, "lite/99-lodos.gschema.override")
                override.parentFile?.mkdirs()
                override.writeText(body)
                binds += override.absolutePath to "$GUEST_SCHEMA_DIR/99-lodos.gschema.override"
            } else {
                val override = File(p.rootfsDir, "${GUEST_SCHEMA_DIR.removePrefix("/")}/99-lodos.gschema.override")
                override.parentFile?.mkdirs()
                if (override.exists()) override.delete()
                override.writeText(body)
                override.setReadable(true, false)
            }
        }
        binds.forEach { (h, g) -> a += listOf("-b", if (runner == GuestRunner.PROOT && h == g) h else "$h:$g") }
        if (runner == GuestRunner.PROOT) a += listOf("-w", effectiveWorkDir(spec)) else a += "--"
        a += listOf("/usr/bin/env", "-i")
        guestEnv(spec).forEach { (k, v) -> a += "$k=$v" }
        a += effectiveCmd(spec)
        return a
    }

    private const val GUEST_SCHEMA_DIR = "/usr/share/glib-2.0/schemas"
}
