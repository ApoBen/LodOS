// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import java.nio.file.Files
import java.nio.file.LinkOption
import java.nio.file.Paths
import org.lodos.app.DESKTOP_APPS_SCRIPT
import org.lodos.app.desktopPackagesScript
import org.lodos.app.guest.RetiredApps
import org.lodos.app.guestSetupScript
import org.lodos.app.setup.InstallStages

/**
 * First install: turns the freshly extracted base Debian archive (no compositor, shell or init) into the desktop.
 * Until 12-22 only the debug ProbeActivity did this, so an install through the setup wizard never got a desktop.
 */
object DesktopProvisioner {
    /** [weight] is the step's share of the progress bar. An [optional] step may fail without failing the install. */
    class Step(val name: String, val script: String, val weight: Int, val optional: Boolean = false)

    private const val RUNTIME_STAMP = "var/lib/lodos/runtime.apk-stamp"

    private val REQUIRED_FILES = listOf(
        "usr/bin/phoc", "usr/libexec/phosh", "usr/bin/dbus-daemon", "sbin/lodos-init", "usr/local/lib/lodos/wait-for",
        "etc/systemd/system/lodos-phosh.target", "etc/systemd/system/lodos-phoc.service",
        "etc/systemd/system/lodos-phosh.service",
    )

    /** Checks the files themselves, not a stamp: also repairs an install that was interrupted half way. */
    fun needsRun(rootfs: File): Boolean = missing(rootfs) != null

    /** Links count as present: guest hard links are symlinks to a token that does not resolve on the host. */
    private fun missing(rootfs: File): String? =
        REQUIRED_FILES.firstOrNull { !Files.exists(File(rootfs, it).toPath(), LinkOption.NOFOLLOW_LINKS) }

    /** Runs in order, each as guest root. All need network except the first. */
    fun steps(): List<Step> = listOf(
        Step("setup", guestSetupScript(), 2),
        Step("desktop", withAptStatus(desktopPackagesScript()), 48),
        Step("apps", withAptStatus(DESKTOP_APPS_SCRIPT), 35, optional = true),
        Step("services", withAptStatus(SessionServices.packagesScript()), 10, optional = true),
        Step("defaults", withAptStatus(RetiredApps.installScript()), 5, optional = true),
    )

    /** apt then reports progress lines on stdout, see [InstallStages.parseAptStatus]. Only for this process, not for the user's apt. */
    private fun withAptStatus(script: String): String =
        "mkdir -p /var/lib/lodos; printf '%s\\n' 'APT::Status-Fd \"1\";' > /var/lib/lodos/apt-progress.conf\n" +
            "export APT_CONFIG=/var/lib/lodos/apt-progress.conf\n" + script

    /**
     * Runs every step through [runStep] (script, line callback -> exit code) and then installs the runtime.
     * Returns null on success, else what failed.
     */
    fun run(
        rootfs: File,
        nativeLibDir: File,
        runStep: (Step, (String) -> Unit) -> Int,
        onProgress: (percent: Int, detail: String) -> Unit,
    ): String? {
        var done = 0
        for (step in steps()) {
            onProgress(done, "")
            var last = ""
            val rc = runStep(step) { line ->
                InstallStages.parseAptStatus(line)?.let { apt ->
                    onProgress(done + step.weight * apt.percent / 100, apt.description)
                }
                if (line.startsWith("E: ") || line.startsWith("dpkg: error")) last = line
            }
            if (rc != 0 && !step.optional) return "${step.name}: ${last.ifBlank { "exit code $rc" }}"
            done += step.weight
        }
        runCatching { installRuntime(rootfs, nativeLibDir) }.onFailure { return "runtime: ${it.message}" }
        return missing(rootfs)?.let { "missing /$it" }
    }

    /** Brings init, shims and units of an existing install up to date after an app update. [apkStamp] names the APK. */
    fun refreshRuntime(rootfs: File, nativeLibDir: File, apkStamp: String): Boolean {
        val stamp = File(rootfs, RUNTIME_STAMP)
        if (stamp.isFile && stamp.readText() == apkStamp) return false
        installRuntime(rootfs, nativeLibDir)
        stamp.apply { parentFile?.mkdirs() }.writeText(apkStamp)
        return true
    }

    /** Init, shims and service units of the desktop session. Needs the dbus package's system.conf to be installed. */
    fun installRuntime(rootfs: File, nativeLibDir: File) {
        fun copyNative(name: String, destination: String) {
            val source = File(nativeLibDir, name)
            check(source.isFile) { "missing packaged runtime: $name" }
            val target = File(rootfs, destination)
            target.parentFile?.mkdirs()
            // Replace instead of overwrite: a leftover process may still execute the old file (ETXTBSY).
            val tmp = File(target.path + ".new")
            source.inputStream().use { input -> tmp.outputStream().use(input::copyTo) }
            check(tmp.setExecutable(true, false) || tmp.canExecute()) { "cannot mark $destination executable" }
            check(tmp.renameTo(target)) { "cannot install $destination" }
        }
        copyNative("liblodos_init.so", "sbin/lodos-init")
        copyNative("liblodos_systemctl.so", "bin/systemctl.lodos")
        copyNative("liblodos_elogind_shim.so", "usr/local/lib/lodos/libelogind_shim.so")
        File(rootfs, "run/lodos-host").mkdirs()

        val systemConf = File(rootfs, "usr/share/dbus-1/system.conf")
        if (systemConf.isFile) {
            val original = systemConf.readText()
            if ("<user>messagebus</user>" in original) File(rootfs, "usr/share/dbus-1/system.conf.lodos-orig").writeText(original)
            systemConf.writeText(original.replace(Regex("(?m)^\\s*<user>messagebus</user>\\s*$"), ""))
        }
        val units = File(rootfs, "etc/systemd/system").apply { mkdirs() }
        val targetWants = File(units, "lodos-phosh.target.wants").apply { mkdirs() }
        File(units, "lodos-phosh.target").writeText("""
            [Unit]
            Description=LodOS Phosh desktop
            Wants=dbus.service elogind.service lodos-phoc.service lodos-phosh.service
        """.trimIndent() + "\n")
        File(rootfs, "usr/local/lib/lodos").mkdirs()
        File(rootfs, "usr/local/lib/lodos/wait-for").apply {
            writeText("""
                #!/bin/sh
                n=150
                while [ "${'$'}n" -gt 0 ]; do
                  case "${'$'}1" in
                    sock) [ -S "${'$'}2" ] && exit 0 ;;
                    bus) busctl --"${'$'}2" list 2>/dev/null | grep -q "^${'$'}3 " && exit 0 ;;
                  esac
                  sleep 0.1
                  n=${'$'}((n - 1))
                done
                exit 1
            """.trimIndent() + "\n")
            setExecutable(true, false)
        }
        File(rootfs, "etc/pam.d/phosh").apply {
            parentFile?.mkdirs()
            writeText("auth sufficient pam_permit.so\naccount sufficient pam_permit.so\n")
        }
        // One bus daemon serves both addresses: it runs as the user anyway, and Android limits an app's child processes.
        File(units, "lodos-sessbus.service").delete()
        File(targetWants, "lodos-sessbus.service").delete()
        File(rootfs, "usr/local/lib/lodos/bus.conf").apply { parentFile?.mkdirs() }.writeText(BUS_CONFIG)
        File(units, "dbus.service").writeText("""
            [Unit]
            Description=D-Bus session and system bus (LodOS)
            [Service]
            Type=simple
            ExecStartPre=/bin/rm -f /run/dbus/system_bus_socket /run/dbus/pid /run/lodos/session_bus
            ExecStart=/usr/bin/dbus-daemon --config-file=/usr/local/lib/lodos/bus.conf --nofork --nopidfile
            [Install]
            WantedBy=lodos-phosh.target
        """.trimIndent() + "\n")
        File(units, "elogind.service").writeText("""
            [Unit]
            Description=elogind (LodOS)
            After=dbus.service
            Requires=dbus.service
            [Service]
            Type=simple
            Environment=DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
            Environment=LD_PRELOAD=/usr/local/lib/lodos/libelogind_shim.so
            ExecStartPre=/usr/local/lib/lodos/wait-for sock /run/dbus/system_bus_socket
            ExecStart=/usr/libexec/elogind
            [Install]
            WantedBy=lodos-phosh.target
        """.trimIndent() + "\n")
        File(units, "lodos-phoc.service").writeText("""
            [Unit]
            Description=Phoc nested on the Android display
            After=dbus.service
            Requires=dbus.service
            [Service]
            Type=simple
            Restart=always
            RestartSec=1
            Environment=DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
            Environment=DBUS_SESSION_BUS_ADDRESS=unix:path=/run/lodos/session_bus
            Environment=GSETTINGS_BACKEND=memory
            Environment=XDG_CURRENT_DESKTOP=Phosh:GNOME
            Environment=XDG_SESSION_TYPE=wayland
            Environment=XDG_SESSION_DESKTOP=phosh
            Environment=PANVK_KBASE_SYNC_FILE=eventfd
            Environment=LODOS_KBASE_GROUP_PRIO=HIGH
            ExecStartPre=/bin/sh -c 'rm -f /run/lodos/wayland-0 /run/lodos/wayland-0.lock /tmp/.X0-lock'
            ExecStartPre=/usr/local/lib/lodos/wait-for sock /run/lodos/session_bus
            ExecStartPre=/usr/local/lib/lodos/wait-for sock /run/lodos-host/wayland-0
            ExecStart=/usr/bin/phoc -C /tmp/lodos-desk-phoc.ini
            [Install]
            WantedBy=lodos-phosh.target
        """.trimIndent() + "\n")
        File(units, "lodos-phosh.service").writeText("""
            [Unit]
            Description=Phosh shell
            After=lodos-phoc.service
            Requires=lodos-phoc.service
            [Service]
            Type=simple
            Restart=always
            RestartSec=1
            Environment=DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
            Environment=DBUS_SESSION_BUS_ADDRESS=unix:path=/run/lodos/session_bus
            Environment=GSETTINGS_BACKEND=memory
            Environment=XDG_CURRENT_DESKTOP=Phosh:GNOME
            Environment=XDG_SESSION_TYPE=wayland
            Environment=XDG_SESSION_DESKTOP=phosh
            Environment=WAYLAND_DISPLAY=wayland-0
            ExecStartPre=/usr/local/lib/lodos/wait-for sock /run/lodos/wayland-0
            ExecStart=/usr/libexec/phosh
            [Install]
            WantedBy=lodos-phosh.target
        """.trimIndent() + "\n")
        for (unit in listOf("dbus", "elogind", "lodos-phoc", "lodos-phosh")) {
            val link = File(targetWants, "$unit.service")
            link.delete()
            Files.createSymbolicLink(link.toPath(), Paths.get("/etc/systemd/system/$unit.service"))
        }
    }
}

/** One <listen> per bus address: with a list in --address the daemon opens only the first (no system bus, Bazaar crashed). */
internal val BUS_CONFIG = """
    <!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
    <busconfig>
      <include>/usr/share/dbus-1/session.conf</include>
      <listen>unix:path=/run/lodos/session_bus</listen>
      <listen>unix:path=/run/dbus/system_bus_socket</listen>
    </busconfig>
""".trimIndent() + "\n"
