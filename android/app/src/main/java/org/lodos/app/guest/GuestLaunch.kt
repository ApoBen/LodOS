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

data class GuestSpec(
    val paths: GuestPaths,
    val cmd: List<String> = emptyList(),
    val lite: LiteProfile? = null,
    val settingsEnv: Map<String, String> = emptyMap(),
    val extraEnv: Map<String, String> = emptyMap(),
    /** host -> guest */
    val extraBinds: List<Pair<String, String>> = emptyList(),
    val waylandDisplay: String = "wayland-0",
    val workDir: String = "/root",
    /** T048: true -> guest command is /sbin/lodos-init (PID1 of the guest tree); [cmd] ignored. */
    val lodosInit: Boolean = false,
    /** Arguments for /sbin/lodos-init, used by managed desktop sessions. */
    val lodosInitArgs: List<String> = emptyList(),
    /** Optional device-presence override for deterministic callers/tests; null probes the host device. */
    val kgslPresent: Boolean? = null,
    /** Optional /dev/mali0 presence override (T183); null probes the host device. */
    val maliPresent: Boolean? = null,
    /** Experimental fast fstat mode, explicitly enabled for desktop session launches only. */
    val prootFastFstat: Boolean = false,
)

/** Pure builder for the app-uid proot guest command (T046). No process spawn here. */
object GuestLaunch {
    const val PROOT = "libproot.so"
    const val LOADER = "libproot_loader.so"
    const val GUEST_RUN = "/run/lodos"
    /** Private session bus socket, created by the lodos-sessbus unit; never the Android host bus. */
    const val GUEST_SESSION_BUS = "$GUEST_RUN/session_bus"
    const val GUEST_SESSION_BUS_ADDRESS = "unix:path=$GUEST_SESSION_BUS"
    const val GUEST_AUDIO_SOCKET = "$GUEST_RUN/audio.sock"
    const val GUEST_PULSE_SOCKET = "$GUEST_RUN/pulse/native.sock"
    const val LODOS_INIT = "/sbin/lodos-init"
    const val GUEST_PATH = "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

    fun validate(spec: GuestSpec) {
        val p = spec.paths
        val all = listOfNotNull(p.nativeLibDir, p.filesDir, p.rootfsDir, p.runDir, p.tmpDir, p.sdcard, p.shmDir) +
            spec.extraBinds.flatMap { listOf(it.first, it.second) }
        all.forEach { require(it.startsWith("/")) { "relative path: '$it'" } }
        require(File(p.rootfsDir).isDirectory) { "rootfs missing: ${p.rootfsDir}" }
        require(effectiveCmd(spec).isNotEmpty()) { "empty cmd" }
    }

    fun effectiveCmd(spec: GuestSpec): List<String> = if (spec.lodosInit) listOf(LODOS_INIT) + spec.lodosInitArgs else spec.cmd

    fun prootPath(p: GuestPaths) = "${p.nativeLibDir}/$PROOT"
    fun loaderPath(p: GuestPaths) = "${p.nativeLibDir}/$LOADER"

    /** Env for the proot process itself (host side). */
    fun hostEnv(spec: GuestSpec): Map<String, String> = linkedMapOf(
        "PROOT_LOADER" to loaderPath(spec.paths),
        "PROOT_TMP_DIR" to spec.paths.tmpDir,
    ).apply {
        if (spec.prootFastFstat) put("PROOT_FAST_FSTAT", "1")
        putAll(org.lodos.app.device.TurnipIcd.hostEnv(
            spec.paths.filesDir,
            spec.settingsEnv["LODOS_GPU_DRIVER"],
        ))
    }

    /** Clean guest env (passed via `env -i`); lite env merged, extraEnv wins. */
    fun guestEnv(spec: GuestSpec): Map<String, String> {
        val gpuPlan = guestGpuPlan(spec)
        val e = linkedMapOf(
            "HOME" to "/root",
            "PATH" to GUEST_PATH,
            "TERM" to "xterm",
            "LANG" to "C.UTF-8",
            "XDG_RUNTIME_DIR" to GUEST_RUN,
            "DBUS_SESSION_BUS_ADDRESS" to GUEST_SESSION_BUS_ADDRESS,
            "WAYLAND_DISPLAY" to spec.waylandDisplay,
            "PULSE_SERVER" to "unix:$GUEST_PULSE_SOCKET",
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
        )
    }

    /** hostEnv + guestEnv (guest keys never shadow PROOT_*). */
    fun buildEnv(spec: GuestSpec): Map<String, String> {
        validate(spec)
        return LinkedHashMap(guestEnv(spec)).apply { putAll(hostEnv(spec)) }
    }

    fun buildArgv(spec: GuestSpec): List<String> {
        validate(spec)
        val p = spec.paths
        val a = mutableListOf(
            prootPath(p), "-0", "-r", p.rootfsDir,
            "--link2symlink", "--sysvipc", "--kill-on-exit",
            "-b", "/dev",
            "-b", "${p.shmDir ?: p.tmpDir}:/dev/shm",
            "-b", "/proc",
            "-b", "/sys",
            "-b", "${p.runDir}:$GUEST_RUN",
        )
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
        fakes.forEach { (path, body) ->
            if (!runCatching { File(path).readBytes() }.isSuccess) runCatching {
                val f = File(fakeDir, path.removePrefix("/").replace('/', '_'))
                f.parentFile?.mkdirs(); f.writeText(body)
                a += listOf("-b", "${f.absolutePath}:$path")
            }
        }
        // btop lists /sys/devices itself (denied on Android): bind a fake listing, then re-bind the
        // real readable children on top so GPU/sysfs lookups keep working.
        if (File("/sys/devices").list() == null) runCatching {
            val dev = File(fakeDir, "sys_devices")
            val kids = listOf("system", "platform", "virtual", "soc0", "armv8_pmuv3")
            kids.forEach { File(dev, it).mkdirs() }
            a += listOf("-b", "${dev.absolutePath}:/sys/devices")
            kids.filter { File("/sys/devices/$it").exists() }.forEach { a += listOf("-b", "/sys/devices/$it") }
        }
        if (File("/sys/devices/system/cpu").list() == null) runCatching {
            val cpu = File(fakeDir, "sys_cpu")
            for (i in 0 until n) File(cpu, "cpu$i").mkdirs()
            listOf("online", "possible", "present").forEach { File(cpu, it).writeText("0-${n - 1}\n") }
            a += listOf("-b", "${cpu.absolutePath}:/sys/devices/system/cpu")
        }
        p.sdcard?.let { a += listOf("-b", "$it:/sdcard") }
        guestGpuPlan(spec).binds.forEach { device -> a += listOf("-b", device) }
        spec.extraBinds.forEach { (h, g) -> a += listOf("-b", "$h:$g") }
        spec.lite?.let { profile ->
            val override = File(p.filesDir, "lite/99-lodos.gschema.override")
            override.parentFile?.mkdirs()
            override.writeText(LiteMode.toGsettings(profile).joinToString("\n", postfix = "\n"))
            a += listOf("-b", "${override.absolutePath}:$GUEST_SCHEMA_DIR/99-lodos.gschema.override")
        }
        a += listOf("-w", spec.workDir, "/usr/bin/env", "-i")
        guestEnv(spec).forEach { (k, v) -> a += "$k=$v" }
        a += effectiveCmd(spec)
        return a
    }

    private const val GUEST_SCHEMA_DIR = "/usr/share/glib-2.0/schemas"
}
