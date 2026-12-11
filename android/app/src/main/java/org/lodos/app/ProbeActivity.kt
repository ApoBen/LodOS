// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import android.app.Activity
import android.os.Bundle
import android.os.Process
import android.system.Os
import android.util.DisplayMetrics
import android.util.Log
import java.io.File
import java.util.concurrent.TimeUnit
import org.lodos.app.device.AndroidDeviceFacts
import org.lodos.app.device.DeviceClass
import org.lodos.app.guest.GuestLaunch
import org.lodos.app.guest.GuestPaths
import org.lodos.app.guest.GuestUserSetup
import org.lodos.app.guest.SystemctlShim
import org.lodos.app.session.CompositorIni

internal const val FC_CACHE_STAMP = "/var/lib/lodos/fc-cache.stamp"
internal const val DESKTOP_APPS_STAMP = "/var/lib/lodos/desktop-apps.stamp"
internal const val DESKTOP_APPS_STAMP_VERSION = "9"

internal val DESKTOP_APPS_PACKAGES = listOf(
    "nautilus",
    "mousepad",  // T456: replaces gnome-text-editor
    "micro",     // T456: default terminal editor (nano stays as fallback)
    "gnome-console",
    "gnome-control-center",
    "fastfetch",
    "squeekboard",
    "adwaita-icon-theme",
    "hicolor-icon-theme",  // T659: hicolor index.theme + fallback icons (Phosh grid grey icons)
    "librsvg2-common",     // T659: gdk-pixbuf SVG loader for symbolic icons
    "gsettings-desktop-schemas",
    "locales",
    "tzdata",
    "python3-gi",
    "gir1.2-gtk-4.0",
    "gir1.2-adw-1",
    "x11-utils",  // T454: xwininfo for the app smoke test (X11 apps such as Krita run via XWayland)
)

internal val FONT_CACHE_WARM_SCRIPT = """
    if command -v fc-cache >/dev/null 2>&1; then
      if [ ! -f "$FC_CACHE_STAMP" ] || { [ -d /usr/share/fonts ] && { [ /usr/share/fonts -nt "$FC_CACHE_STAMP" ] || [ -n "${'$'}(find /usr/share/fonts -newer "$FC_CACHE_STAMP" -print -quit 2>/dev/null)" ]; }; }; then
        mkdir -p /var/lib/lodos
        if fc-cache -f; then touch "$FC_CACHE_STAMP"; fi
      fi
    fi
""".trimIndent()

internal val DESKTOP_APPS_SCRIPT = """
    set -e
    export DEBIAN_FRONTEND=noninteractive
    missing=""
    for p in ${DESKTOP_APPS_PACKAGES.joinToString(" ")}; do
      dpkg -s "${'$'}p" 2>/dev/null | grep -q '^Status: install ok installed' || missing="${'$'}{missing:-} ${'$'}p"
    done
    stamp_ver=""
    if [ -f "$DESKTOP_APPS_STAMP" ]; then
      stamp_ver="${'$'}(cat "$DESKTOP_APPS_STAMP" 2>/dev/null || true)"
    fi
    if [ "${'$'}stamp_ver" != "$DESKTOP_APPS_STAMP_VERSION" ] || [ -n "${'$'}missing" ]; then
      apt-get update -q
      apt-get install -y -q --no-install-recommends \
        ${DESKTOP_APPS_PACKAGES.joinToString(" ")} \
        systemd- systemd-sysv- dbus-user-session- libpam-systemd-
      # Disable unsupported Tracker3 and LocalSearch3 D-Bus activation.
      for f in /usr/share/dbus-1/services/org.freedesktop.Tracker3*.service /usr/share/dbus-1/services/org.freedesktop.LocalSearch3*.service; do
        if [ -f "${'$'}f" ]; then mv "${'$'}f" "${'$'}f.disabled"; fi
      done
      grep -q '^tr_TR.UTF-8' /etc/locale.gen 2>/dev/null || echo 'tr_TR.UTF-8 UTF-8' >> /etc/locale.gen
      locale-gen tr_TR.UTF-8 || true
      glib-compile-schemas /usr/share/glib-2.0/schemas || true
      apt-get clean
      mkdir -p /var/lib/lodos
      printf '%s\n' "$DESKTOP_APPS_STAMP_VERSION" > "$DESKTOP_APPS_STAMP"
    fi
""".trimIndent() + "\n" + FONT_CACHE_WARM_SCRIPT

internal fun desktopPackagesScript(): String = """
    set -e
    mkdir -p /etc/apt/apt.conf.d
    printf '%s\n' 'APT::Sandbox::User "root";' 'APT::Install-Recommends "false";' > /etc/apt/apt.conf.d/01lodos
    export DEBIAN_FRONTEND=noninteractive
    missing=""
    for p in phoc phosh dbus elogind sysvinit-core libpam-elogind dbus-x11 wl-clipboard \
             libglib2.0-bin gnome-settings-daemon-common hicolor-icon-theme shared-mime-info xkb-data \
             ${SystemctlShim.REQUIRED_PACKAGES.joinToString(" ")}; do
      dpkg -s "${'$'}p" 2>/dev/null | grep -q '^Status: install ok installed' || missing="${'$'}{missing:-} ${'$'}p"
    done
    for p in systemd systemd-sysv dbus-user-session libpam-systemd; do
      dpkg -s "${'$'}p" 2>/dev/null | grep -q '^Status: install ok installed' && missing="${'$'}{missing:-} swap"
    done
    if [ -n "${'$'}missing" ]; then
      apt-get update -q
      apt-get install -y -q --allow-remove-essential --no-install-recommends \
        phoc phosh dbus elogind sysvinit-core libpam-elogind dbus-x11 wl-clipboard \
        libglib2.0-bin gnome-settings-daemon-common librsvg2-common hicolor-icon-theme shared-mime-info \
        ${SystemctlShim.REQUIRED_PACKAGES.joinToString(" ")} \
        systemd- systemd-sysv- dbus-user-session- libpam-systemd-
      apt-get clean
    fi
""".trimIndent() + "\n" + FONT_CACHE_WARM_SCRIPT + "\n" + GuestUserSetup.ENSURE_USER_SHELL_SCRIPT

internal fun gnomeShellPackagesScript(): String = """
    set -e
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -q
    apt-get install -y -q --no-install-recommends \
      gnome-shell xwayland xwayland-run dbus-system-bus-common gnome-session-bin mutter-common-bin \
      adwaita-icon-theme librsvg2-common hicolor-icon-theme shared-mime-info gsettings-desktop-schemas fonts-cantarell \
      systemd- systemd-sysv- dbus-user-session- libpam-systemd-
    apt-get clean
""".trimIndent() + "\n" + FONT_CACHE_WARM_SCRIPT

/**
 * T017/T020: app-uid probes (R8/R10/R13).
 * Default (T017): adb shell am start -n org.lodos.app/.ProbeActivity
 * Rootfs  (T020): adb shell am start -n org.lodos.app/.ProbeActivity -e probe rootfs [-e tarball /path/to/tar.gz]
 */
class ProbeActivity : Activity() {

    private var started = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (started) return
        started = true
        val mode = intent?.getStringExtra("probe") ?: intent?.getStringExtra("action") ?: "default"
        val debuggable = applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0
        // T470: rootfs mode takes a tarball path from the intent and skips SHA-256 verification; debug builds only.
        if (mode == "rootfs" && debuggable) {
            val tarball = intent?.getStringExtra("tarball") ?: DEFAULT_TARBALL
            val rootfsName = intent?.getStringExtra("rootfs") ?: "rootfs"
            Thread({ runRootfsProbe(tarball, rootfsName) }, "lodos-rfs-probe").start()
        } else if (mode == "desktop-packages" && debuggable) {
            Thread({ installDesktopPackages() }, "lodos-desktop-packages").start()
        } else if (mode == "desktop-apps" && debuggable) {
            Thread({ installDesktopApps() }, "lodos-desktop-apps").start()
        } else if (mode == "guest-root" && debuggable) {
            Thread({ runGuestRootScript() }, "lodos-guest-root").start()
        } else if ((mode == "clip-set" || mode == "clip-get") && debuggable) {
            // T500 test harness: set/read the Android primary clip (text) while this activity is in front
            Thread({
                Thread.sleep(1500)
                val cm = getSystemService(android.content.ClipboardManager::class.java)
                if (mode == "clip-set") {
                    cm.setPrimaryClip(android.content.ClipData.newPlainText("t500", intent.getStringExtra("text").orEmpty()))
                    log("CLIP_SET_DONE")
                } else {
                    log("CLIP_GET=" + cm.primaryClip?.getItemAt(0)?.text)
                }
            }, "lodos-clip-probe").start()
        } else if (mode == "gnome-shell-pkgs" && debuggable) {
            Thread({ installGnomeShellPackages() }, "lodos-gnome-shell-pkgs").start()
        } else {
            Thread({ runProbe() }, "lodos-probe").start()
        }
    }

    private external fun probeDmaHeapNative(): String
    private external fun extractRootfsNative(src: String, dst: String): String

    private fun log(msg: String) = Log.i(TAG, msg)

    private fun tail(s: String, n: Int = 300) = s.trim().replace('\n', '|').takeLast(n)

    // ---- T017 default probe ----

    private fun runProbe() {
        try {
            log("uid=${Process.myUid()}")
            val nlib = applicationInfo.nativeLibraryDir
            log("nativeLibraryDir=$nlib files=${File(nlib).list()?.sorted()}")
            probePathSocket(nlib)
            probeProot(nlib)
        } catch (t: Throwable) {
            log("EXC ${t.javaClass.simpleName}: ${t.message}")
        } finally {
            log("PROBE_DONE")
        }
    }

    private fun probePathSocket(nlib: String) {
        val run = File(filesDir, "run").apply { mkdirs() }
        val sock = File(run, "wayland-0")
        sock.delete()
        val errFile = File(cacheDir, "lodos-wl.err")
        val wlBin = File(nlib, "liblodos_wl_bin.so").takeIf { it.exists() } ?: File(nlib, "liblodos_wl.so")
        val p = ProcessBuilder(wlBin.absolutePath, sock.absolutePath)
            .redirectErrorStream(true)
            .redirectOutput(errFile)
            .start()
        try {
            Thread.sleep(1000)
            val out = errFile.takeIf { it.exists() }?.readText() ?: ""
            if (sock.exists()) log("PATHSOCK ok ${sock.absolutePath} | ${tail(out, 200)}")
            else log("PATHSOCK fail alive=${p.isAlive} ${tail(out)}")
        } finally {
            p.destroy()
            if (!p.waitFor(2, TimeUnit.SECONDS)) p.destroyForcibly()
            sock.delete()
        }
    }

    private fun probeProot(nlib: String) {
        val pb = ProcessBuilder("$nlib/libproot.so", "-0", "/system/bin/id")
        pb.environment()["PROOT_LOADER"] = "$nlib/libproot_loader.so"
        pb.environment()["PROOT_TMP_DIR"] = cacheDir.absolutePath
        val outF = File(cacheDir, "proot.out")
        val errF = File(cacheDir, "proot.err")
        val p = pb.redirectOutput(outF).redirectError(errF).start()
        if (!p.waitFor(20, TimeUnit.SECONDS)) {
            p.destroyForcibly()
            log("PROOT fail rc=timeout ${tail(errF.readText())}")
            return
        }
        val rc = p.exitValue()
        val out = outF.readText()
        val err = errF.readText()
        if (rc == 0 && out.contains("uid=0")) log("PROOT ok ${tail(out)}${if (err.isNotBlank()) " | err: " + tail(err, 200) else ""}")
        else log("PROOT fail rc=$rc out=${tail(out, 150)} ${tail(err)}")
    }

    // ---- T020 rootfs + apt + dma_heap probe ----

    private data class CmdRes(val rc: Int, val out: String, val err: String, val ms: Long, val timedOut: Boolean = false)

    private fun runRootfsProbe(tarballArg: String, rootfsName: String) {
        val tAll = System.currentTimeMillis()
        try {
            log("uid=${Process.myUid()}")
            val nlib = applicationInfo.nativeLibraryDir
            log("nativeLibraryDir=$nlib")

            // 1. /dev/dma_heap/system probe at app uid (R8/R11)
            val dma = try {
                probeDmaHeapNative()
            } catch (t: Throwable) {
                "fail exc=${t.javaClass.simpleName}:${t.message}"
            }
            log("DMAHEAP $dma")

            require(rootfsName == "rootfs" || rootfsName == "rootfs2") { "invalid rootfs name" }
            val rootfs = File(filesDir, rootfsName)
            val prootTmp = File(cacheDir, "proot-tmp").apply { mkdirs() }
            val shmDir = File(filesDir, "shm").apply { mkdirs() }
            try {
                Os.chmod(shmDir.absolutePath, 0x3ff) // 01777
            } catch (_: Throwable) {
            }

            // 2. Extract rootfs (idempotent: skip if <filesDir>/rootfs/etc/debian_version exists)
            if (!ensureRootfs(nlib, prootTmp, rootfs, tarballArg)) return

            // 3. Guest setup (apt/dpkg/dns/groups/policy-rc.d, same as scripts/guest-setup.sh)
            val setupCmd = """
                set -e
                mkdir -p /etc/apt/apt.conf.d /etc/dpkg/dpkg.cfg.d
                printf '%s\n' 'APT::Sandbox::User "root";' 'Acquire::Retries "3";' 'APT::Install-Recommends "false";' > /etc/apt/apt.conf.d/01lodos
                printf '%s\n' 'force-unsafe-io' > /etc/dpkg/dpkg.cfg.d/01lodos
                for g in aid_inet:3003 aid_net_raw:3004 aid_net_admin:3005 aid_net_bw_stats:3006 aid_net_bw_acct:3007 aid_everybody:9997; do
                  n=${'$'}{g%%:*}; id=${'$'}{g##*:}
                  grep -q "^${'$'}n:" /etc/group || echo "${'$'}n:x:${'$'}id:root,lodos" >> /etc/group
                done
                if [ -L /etc/resolv.conf ] || ! grep -q '^nameserver' /etc/resolv.conf 2>/dev/null; then
                  rm -f /etc/resolv.conf
                  printf 'nameserver 8.8.8.8\nnameserver 1.1.1.1\n' > /etc/resolv.conf
                fi
                printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
                chmod 755 /usr/sbin/policy-rc.d
                echo cfg-ok
            """.trimIndent() + "\n" + GuestUserSetup.ENSURE_USER_SHELL_SCRIPT
            val rSetup = runGuest(nlib, prootTmp, shmDir, rootfs, "setup", setupCmd, 60)
            if (rSetup.rc == 0) log("RFS setup ok (${rSetup.ms}ms)")
            else {
                log("RFS setup fail rc=${rSetup.rc} out=${tail(rSetup.out, 150)} err=${tail(rSetup.err)}")
                return
            }

            // 4. cat /etc/debian_version
            val rVer = runGuest(nlib, prootTmp, shmDir, rootfs, "ver", "cat /etc/debian_version", 30)
            if (rVer.rc == 0 && rVer.out.trim().isNotEmpty()) {
                log("RFS debian_version ok ${tail(rVer.out, 80)} (${rVer.ms}ms)")
            } else {
                log("RFS debian_version fail rc=${rVer.rc} out=${tail(rVer.out, 100)} err=${tail(rVer.err)}")
            }

            // 5. id -u
            val rId = runGuest(nlib, prootTmp, shmDir, rootfs, "id", "id -u", 30)
            if (rId.rc == 0 && rId.out.trim() == "0") {
                log("RFS id ok uid=${rId.out.trim()} (${rId.ms}ms)")
            } else {
                log("RFS id fail rc=${rId.rc} out=${tail(rId.out, 80)} err=${tail(rId.err)}")
            }

            // 6. apt-get update
            val rUpd = runGuest(nlib, prootTmp, shmDir, rootfs, "apt-update", "apt-get update -q", 300)
            if (rUpd.rc == 0) {
                log("RFS apt-update ok (${rUpd.ms}ms)")
            } else {
                log("RFS apt-update fail rc=${rUpd.rc} (${rUpd.ms}ms) out=${tail(rUpd.out, 200)} err=${tail(rUpd.err)}")
                return
            }

            // 7. apt-get install -y --no-install-recommends hello
            val rIns = runGuest(
                nlib, prootTmp, shmDir, rootfs, "apt-install",
                "apt-get install -y -q --no-install-recommends hello",
                300
            )
            if (rIns.rc == 0) {
                log("RFS apt-install ok (${rIns.ms}ms)")
            } else {
                log("RFS apt-install fail rc=${rIns.rc} (${rIns.ms}ms) out=${tail(rIns.out, 200)} err=${tail(rIns.err)}")
                return
            }

            // 8. hello
            val rHello = runGuest(nlib, prootTmp, shmDir, rootfs, "hello", "hello", 30)
            if (rHello.rc == 0 && rHello.out.contains("Hello, world")) {
                log("RFS hello ok ${tail(rHello.out, 120)} (${rHello.ms}ms)")
            } else {
                log("RFS hello fail rc=${rHello.rc} out=${tail(rHello.out, 150)} err=${tail(rHello.err)}")
            }
        } catch (t: Throwable) {
            log("RFS EXC ${t.javaClass.simpleName}: ${t.message}")
        } finally {
            log("RFS_DONE total=${System.currentTimeMillis() - tAll}ms")
        }
    }

    /** Debug harness provisioning for the phone's first app-uid phosh run. */
    private fun installDesktopPackages() {
        try {
            val rootfs = File(filesDir, "rootfs")
            check(File(rootfs, "etc/debian_version").isFile) { "rootfs missing; run rootfs probe first" }
            val result = runGuest(
                applicationInfo.nativeLibraryDir,
                File(cacheDir, "proot-tmp").apply { mkdirs() },
                File(filesDir, "shm").apply { mkdirs() },
                rootfs,
                "desktop-packages",
                desktopPackagesScript(),
                900,
            )
            if (result.rc == 0) {
                installDesktopRuntime(rootfs)
                log("DESKTOP_PACKAGES_DONE")
            }
            else log("DESKTOP_PACKAGES_FAILED rc=${result.rc} ${tail(result.err, 400)}")
        } catch (t: Throwable) {
            log("DESKTOP_PACKAGES_FAILED ${t.javaClass.simpleName}: ${t.message}")
        }
    }

    /** T246: GNOME apps for the phosh favorites (debug harness; release gets them via rootfs image). */
    private fun installDesktopApps() {
        try {
            val rootfs = File(filesDir, "rootfs")
            check(File(rootfs, "etc/debian_version").isFile) { "rootfs missing; run rootfs probe first" }
            val result = runGuest(
                applicationInfo.nativeLibraryDir,
                File(cacheDir, "proot-tmp").apply { mkdirs() },
                File(filesDir, "shm").apply { mkdirs() },
                rootfs,
                "desktop-apps",
                DESKTOP_APPS_SCRIPT,
                1800,
            )
            if (result.rc == 0) log("DESKTOP_APPS_DONE")
            else log("DESKTOP_APPS_FAILED rc=${result.rc} ${tail(result.err, 400)}")
        } catch (t: Throwable) {
            log("DESKTOP_APPS_FAILED ${t.javaClass.simpleName}: ${t.message}")
        }
    }

    /** Debug harness: runs files/run/guest-root.sh as root in the guest (apt installs of staged debs). */
    private fun runGuestRootScript() {
        try {
            val rootfs = File(filesDir, "rootfs")
            check(File(rootfs, "etc/debian_version").isFile) { "rootfs missing; run rootfs probe first" }
            val result = runGuest(
                applicationInfo.nativeLibraryDir,
                File(cacheDir, "proot-tmp").apply { mkdirs() },
                File(filesDir, "shm").apply { mkdirs() },
                rootfs,
                "guest-root",
                File(filesDir, "run/guest-root.sh").readText(),
                1800,
            )
            if (result.rc == 0) log("GUEST_ROOT_DONE")
            else log("GUEST_ROOT_FAILED rc=${result.rc} ${tail(result.err, 400)}")
        } catch (t: Throwable) {
            log("GUEST_ROOT_FAILED ${t.javaClass.simpleName}: ${t.message}")
        }
    }

    /** T248: GNOME Shell (mutter nested, rootful Xwayland) for the gnome-shell session mode (debug harness). */
    private fun installGnomeShellPackages() {
        try {
            val rootfs = File(filesDir, "rootfs")
            check(File(rootfs, "etc/debian_version").isFile) { "rootfs missing; run rootfs probe first" }
            val result = runGuest(
                applicationInfo.nativeLibraryDir,
                File(cacheDir, "proot-tmp").apply { mkdirs() },
                File(filesDir, "shm").apply { mkdirs() },
                rootfs,
                "gnome-shell-pkgs",
                gnomeShellPackagesScript(),
                1800,
            )
            if (result.rc == 0) log("GNOME_SHELL_PKGS_DONE")
            else log("GNOME_SHELL_PKGS_FAILED rc=${result.rc} ${tail(result.err, 400)}")
        } catch (t: Throwable) {
            log("GNOME_SHELL_PKGS_FAILED ${t.javaClass.simpleName}: ${t.message}")
        }
    }

    private fun installDesktopRuntime(rootfs: File) {
        fun copyNative(name: String, destination: String) {
            val source = File(applicationInfo.nativeLibraryDir, name)
            check(source.isFile) { "missing packaged runtime: $name" }
            val target = File(rootfs, destination)
            target.parentFile?.mkdirs()
            source.inputStream().use { input -> target.outputStream().use(input::copyTo) }
            check(target.setExecutable(true, false) || target.canExecute()) { "cannot mark $destination executable" }
        }
        copyNative("liblodos_init.so", "sbin/lodos-init")
        copyNative("liblodos_systemctl.so", "bin/systemctl.lodos")
        copyNative("liblodos_elogind_shim.so", "usr/local/lib/lodos/libelogind_shim.so")
        File(rootfs, "run/lodos-host").mkdirs()

        val systemConf = File(rootfs, "usr/share/dbus-1/system.conf")
        if (systemConf.isFile) {
            val original = systemConf.readText()
            File(rootfs, "usr/share/dbus-1/system.conf.lodos-orig").writeText(original)
            systemConf.writeText(original.replace(Regex("(?m)^\\s*<user>messagebus</user>\\s*$"), ""))
        }
        val units = File(rootfs, "etc/systemd/system").apply { mkdirs() }
        val targetWants = File(units, "lodos-phosh.target.wants").apply { mkdirs() }
        File(units, "lodos-phosh.target").writeText("""
            [Unit]
            Description=LodOS Phosh desktop
            Wants=dbus.service elogind.service lodos-sessbus.service lodos-phoc.service lodos-phosh.service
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
        val displayMetrics = DisplayMetrics()
        @Suppress("DEPRECATION")
        windowManager.defaultDisplay.getRealMetrics(displayMetrics)
        val deviceProfile = DeviceClass.classify(AndroidDeviceFacts.read(this))
        File(rootfs, "tmp/lodos-desk-phoc.ini").apply {
            parentFile?.mkdirs()
            writeText(CompositorIni.render(
                displayMetrics.widthPixels,
                displayMetrics.heightPixels,
                displayMetrics.densityDpi,
                deviceProfile,
            ))
        }
        File(rootfs, "etc/pam.d/phosh").apply {
            parentFile?.mkdirs()
            writeText("auth sufficient pam_permit.so\naccount sufficient pam_permit.so\n")
        }
        File(units, "lodos-sessbus.service").writeText("""
            [Unit]
            Description=LodOS session D-Bus
            After=dbus.service
            Requires=dbus.service
            [Service]
            Type=simple
            ExecStart=/usr/bin/dbus-daemon --session --address=unix:path=/run/lodos/session_bus --nofork --nopidfile
            [Install]
            WantedBy=lodos-phosh.target
        """.trimIndent() + "\n")
        File(units, "dbus.service").writeText("""
            [Unit]
            Description=D-Bus system bus (LodOS)
            [Service]
            Type=simple
            ExecStartPre=/bin/rm -f /run/dbus/system_bus_socket /run/dbus/pid
            ExecStart=/usr/bin/dbus-daemon --system --nofork --nopidfile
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
            After=lodos-sessbus.service
            Requires=lodos-sessbus.service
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
        for (unit in listOf("dbus", "elogind", "lodos-sessbus", "lodos-phoc", "lodos-phosh")) {
            val link = File(targetWants, "$unit.service")
            link.delete()
            java.nio.file.Files.createSymbolicLink(link.toPath(), java.nio.file.Paths.get("/etc/systemd/system/$unit.service"))
        }
    }

    private fun ensureRootfs(nlib: String, prootTmp: File, rootfs: File, tarballArg: String): Boolean {
        val verFile = File(rootfs, "etc/debian_version")
        val shFile = File(rootfs, "bin/sh")
        if (verFile.exists() && shFile.exists()) {
            log("RFS extract ok skipped (exists)")
            return true
        }

        val candidates = listOf(
            File(tarballArg),
            File(cacheDir, "rootfs.tar.gz"),
            File(filesDir, "rootfs.tar.gz")
        )
        val diag = mutableListOf<String>()
        var src: File? = null
        for (c in candidates) {
            try {
                c.inputStream().use { it.read() }
                src = c
                diag.add("${c.absolutePath}:readable")
                break
            } catch (t: Throwable) {
                diag.add("${c.absolutePath}:${t.javaClass.simpleName}(${t.message?.take(60)})")
            }
        }
        if (src == null) {
            log("RFS extract fail no readable tarball: ${diag.joinToString("; ")}")
            return false
        }
        log("RFS tarball src=${src.absolutePath} size=${src.length()} (${diag.joinToString("; ")})")

        val tmpDir = File(filesDir, "${rootfs.name}.tmp")
        cleanTree(tmpDir)
        cleanTree(rootfs)
        tmpDir.mkdirs()

        val t0 = System.currentTimeMillis()
        val summary = try {
            extractRootfsNative(src.absolutePath, tmpDir.absolutePath)
        } catch (t: Throwable) {
            log("RFS extract fail native ${t.javaClass.simpleName}:${t.message}")
            return false
        }
        val ms = System.currentTimeMillis() - t0
        val okFiles = File(tmpDir, "bin/sh").exists() && File(tmpDir, "etc/debian_version").exists()
        if (!okFiles) {
            log("RFS extract fail native (${ms}ms) missing bin/sh or debian_version summary=$summary")
            return false
        }
        if (!tmpDir.renameTo(rootfs)) {
            log("RFS extract fail native rename ${tmpDir.absolutePath} -> ${rootfs.absolutePath}")
            return false
        }
        // Clean staged copy in cacheDir/filesDir if used (never delete /data/local/tmp)
        if (src.parentFile == cacheDir || src.parentFile == filesDir) {
            src.delete()
        }
        log("RFS extract ok native $ms summary=$summary")
        return true
    }

    private fun cleanTree(dir: File) {
        if (!dir.exists()) return
        try {
            ProcessBuilder("/system/bin/chmod", "-R", "u+rwx", dir.absolutePath)
                .redirectErrorStream(true).start().waitFor(30, TimeUnit.SECONDS)
        } catch (_: Throwable) {
        }
        try {
            ProcessBuilder("/system/bin/rm", "-rf", dir.absolutePath)
                .redirectErrorStream(true).start().waitFor(60, TimeUnit.SECONDS)
        } catch (_: Throwable) {
            dir.deleteRecursively()
        }
    }

    private fun runGuest(
        nlib: String,
        prootTmp: File,
        shmDir: File,
        rootfs: File,
        step: String,
        cmd: String,
        timeoutSec: Long
    ): CmdRes {
        val outF = File(cacheDir, "rfs-$step.out")
        val errF = File(cacheDir, "rfs-$step.err")
        val spec = GuestLaunch.setupSpec(
            paths = GuestPaths(
                nativeLibDir = nlib,
                filesDir = filesDir.absolutePath,
                rootfsDir = rootfs.absolutePath,
                runDir = File(filesDir, "run").apply { mkdirs() }.absolutePath,
                tmpDir = prootTmp.absolutePath,
                shmDir = shmDir.absolutePath,
            ),
            cmd = listOf("/bin/sh", "-c", cmd),
            extraEnv = mapOf("DEBIAN_FRONTEND" to "noninteractive"),
        )
        val pb = ProcessBuilder(GuestLaunch.buildArgv(spec))
        pb.environment().remove(GuestLaunch.PROOT_FAST_FSTAT_ENV)
        pb.environment().putAll(GuestLaunch.hostEnv(spec))
        val t0 = System.currentTimeMillis()
        val p = pb.redirectOutput(outF).redirectError(errF).start()
        val ok = p.waitFor(timeoutSec, TimeUnit.SECONDS)
        val ms = System.currentTimeMillis() - t0
        if (!ok) {
            p.destroyForcibly()
            val out = outF.takeIf { it.exists() }?.readText() ?: ""
            val err = errF.takeIf { it.exists() }?.readText() ?: ""
            return CmdRes(-1, out, "timeout(${timeoutSec}s) $err", ms, timedOut = true)
        }
        val rc = p.exitValue()
        val out = outF.takeIf { it.exists() }?.readText() ?: ""
        val err = errF.takeIf { it.exists() }?.readText() ?: ""
        return CmdRes(rc, out, err, ms)
    }

    companion object {
        private const val TAG = "LODOS_PROBE"
        private const val DEFAULT_TARBALL = "/data/local/tmp/lodos/debian-trixie-arm64.tar.gz"

        init {
            System.loadLibrary("lodos_native")
            System.loadLibrary("lodos_rootfs")
        }
    }
}
