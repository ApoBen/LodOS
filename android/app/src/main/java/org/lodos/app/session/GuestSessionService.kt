// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Binder
import android.os.Build
import android.os.IBinder
import android.os.Process
import android.system.Os
import android.util.Log
import java.io.File
import java.nio.file.Files
import java.nio.file.Paths
import java.util.concurrent.Executors
import org.lodos.app.R
import org.lodos.app.onboarding.ProcessLimit
import org.lodos.app.DisplayActivity
import org.lodos.app.GameActivity
import org.lodos.app.guest.GuestSpec
import org.lodos.app.launcher.GameLaunchBridge
import org.lodos.app.launcher.GameLaunchContract
import org.lodos.app.launcher.GameLaunchSocketServer
import org.lodos.app.lite.AndroidDeviceSpec
import org.lodos.app.lite.LiteMode
import org.lodos.app.device.AndroidDeviceFacts
import org.lodos.app.settings.LodosSettingsStore
import org.lodos.app.settings.SettingsEnv
import org.lodos.app.setup.InstallProgress
import org.lodos.app.setup.InstallProgressStore
import org.lodos.app.setup.InstallStage
import org.lodos.app.setup.StageStatus
import org.lodos.app.game.AndroidThermalSource
import org.lodos.app.game.FpsAutoController
import org.lodos.app.game.ThermalFpsGovernor

/**
 * Foreground service owning the guest (T048): proot -> /sbin/lodos-init (PID1) with lite env.
 * Notification has a Stop action. Logs: filesDir/logs/guest-<ts>.log (keep 5).
 */
class GuestSessionService : Service() {
    companion object {
        private const val SOCKET_TIMEOUT = "display socket timeout"
        const val ACTION_START = "org.lodos.app.session.START"
        const val ACTION_STOP = "org.lodos.app.session.STOP"
        const val ACTION_RESTART_COMPOSITOR = "org.lodos.app.session.RESTART_COMPOSITOR"
        const val ACTION_ABORT_GPU_CLIENTS = "org.lodos.app.session.ABORT_GPU_CLIENTS"
        const val ACTION_RESTART_SESSION = "org.lodos.app.session.RESTART_SESSION"
        const val CHANNEL = "guest_session"
        const val NOTIF_ID = 0x10D0
        private const val STORE_NOTIF_ID = 0x10D1
        private const val LIMIT_NOTIF_ID = 4311
        private const val LIMIT_CHANNEL = "limit"
        private const val EXTRA_DISPLAY_HOST_STARTED = "display_host_started"
        private const val EXTRA_DEBUG_AUDIO = "debug_audio_test"
        private const val EXTRA_DEBUG_EXTERNAL_DISPLAY = "debug_external_display"
        private const val TAG = "LodOS.Session"
        @Volatile private var activeDisplayRef: java.lang.ref.WeakReference<DisplayActivity>? = null

        fun setActiveDisplayActivity(activity: DisplayActivity) {
            activeDisplayRef = java.lang.ref.WeakReference(activity)
        }

        /** The user ended the session: its display screen must close, nothing will draw on it again. */
        @Volatile var stoppedByUser = false
            private set

        /** The display server went away with its activity: a session that still runs has lost its screen for good. */
        @Volatile var displayServerStopped = false

        /** The desktop was closed for a game ([DesktopPause]); the display screen starts it again when it is back in front. */
        @Volatile private var closedForGame = false

        fun takeClosedForGame(): Boolean = closedForGame.also { closedForGame = false }

        /** Removing LodOS from the recents screen ends the session, but not a first install that is still running. */
        internal fun removalEndsSession(rootActivity: String?, provisioning: Boolean): Boolean =
            !provisioning && rootActivity in setOf(
                org.lodos.app.MainActivity::class.java.name,
                DisplayActivity::class.java.name,
                org.lodos.app.GameActivity::class.java.name,
            )

        fun clearActiveDisplayActivity(activity: DisplayActivity) {
            if (activeDisplayRef?.get() === activity) activeDisplayRef = null
        }

        // GIO_USE_NETWORK_MONITOR=base: in flatpak sandboxes GIO picks the systemd monitor, which reports offline without systemd-networkd (12-21).
        // T330: skip GTK4 llvmpipe GL init + a11y/gvfs D-Bus waits; GPU mode may set LODOS_GSK_RENDERER=ngl.
        // Emits: export GTK_A11Y=none NO_AT_BRIDGE=1 GIO_USE_VFS=local GIO_USE_NETWORK_MONITOR=base GDK_DEBUG=no-portals GTK_USE_PORTAL=0 GSK_RENDERER=${LODOS_GSK_RENDERER:-cairo}
        internal const val SESSION_GTK_ENV =
            "export GTK_A11Y=none NO_AT_BRIDGE=1 GIO_USE_VFS=local GIO_USE_NETWORK_MONITOR=base GDK_DEBUG=no-portals GTK_USE_PORTAL=0 GSK_RENDERER=\${LODOS_GSK_RENDERER:-cairo}"

        // T356: Firefox ESR (native Wayland + content sandbox off under proot) and LibreOffice (GTK3 Wayland VCL).
        internal const val SESSION_APP_ENV =
            "export MOZ_ENABLE_WAYLAND=1 MOZ_DISABLE_CONTENT_SANDBOX=1 SAL_USE_VCLPLUGIN=gtk3\n" +
                // phoc's EGL_PLATFORM=wayland must not reach apps: X11 EGL clients (Qt xcb, eglGetDisplay) then hand
                // Mesa an X Display as a wl_display -> SIGSEGV (Krita). Mesa detects the platform without it.
                "unset EGL_PLATFORM"

        internal fun adwScheme(dark: Boolean) = if (dark) "prefer-dark" else "prefer-light"

        // T654: flatpak sandboxes see no host gsettings/portal Settings, so dark/light must reach each app via a
        // user override. 12-23: they do see the portal, but the desktop's own GDK_DEBUG=no-portals and GTK_USE_PORTAL=0
        // leaked into them, so GTK 3 programs (Zen, Firefox) stayed light. GTK_THEME is NOT set globally: it makes libadwaita apps (Bazaar) load plain old Adwaita.
        internal fun themeCommands(dark: Boolean): String = listOf(
            "gsettings set org.gnome.desktop.interface color-scheme '${if (dark) "prefer-dark" else "default"}' || true",
            "gsettings set org.gnome.desktop.interface gtk-theme '${if (dark) "Adwaita-dark" else "Adwaita"}' || true",
            "command -v flatpak >/dev/null && flatpak --user override --unset-env=GTK_THEME --unset-env=ADW_DISABLE_PORTAL --unset-env=HDY_DISABLE_PORTAL --unset-env=GDK_DEBUG --unset-env=GTK_USE_PORTAL --env=ADW_DEBUG_COLOR_SCHEME=${adwScheme(dark)} || true",
        ).joinToString("\n")

        internal fun mobileShellScript(favs: String, dark: Boolean = true): String = """#!/bin/sh
set -e
${TerminalLook.COMPILE}
gsettings set org.gnome.desktop.screensaver lock-enabled false
gsettings set org.gnome.desktop.session idle-delay 0
gsettings set org.gnome.desktop.background picture-uri '${Wallpapers.DEFAULT_LIGHT_URI}'
gsettings set org.gnome.desktop.screensaver picture-uri '${Wallpapers.DEFAULT_URI}' || true
gsettings set org.gnome.desktop.background picture-uri-dark '${Wallpapers.DEFAULT_URI}' || true
gsettings set org.gnome.desktop.background picture-options 'zoom' || true
# D-Bus-activated apps (Nautilus, Console...) inherit the bus env, not ours -> export display/TZ/LANG
# libadwaita reads dark mode from the settings portal (absent here); force it via its env knob
export ADW_DEBUG_COLOR_SCHEME=${adwScheme(dark)}
# desktop apps read their settings directly; asking the portal would start three helper processes for every session
export ADW_DISABLE_PORTAL=1 HDY_DISABLE_PORTAL=1
export WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 WEBKIT_DISABLE_DMABUF_RENDERER=1
$SESSION_GTK_ENV
$SESSION_APP_ENV
export GIO_USE_VOLUME_MONITOR=unix TRACKER_DISABLE=1
# Zero-copy (default) uses PanVK dmabuf WSI; sw-WSI only when LODOS_ZERO_COPY=0 or LODOS_PANVK_SW_WSI=1.
if [ "${'$'}{LODOS_GPU_DRIVER:-}" = panvk ] && [ -r /opt/lodos-gpu/panvk/panfrost_icd.aarch64.json ]; then
  export GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink
  export PANVK_DEBUG="${'$'}{PANVK_DEBUG:-no_crc}" PANVK_KBASE_DMA_HEAP="${'$'}{PANVK_KBASE_DMA_HEAP:-/dev/dma_heap/mtk_mm}"
  if [ "${'$'}{LODOS_PANVK_SW_WSI:-}" = 1 ] || { [ -z "${'$'}{LODOS_PANVK_SW_WSI:-}" ] && [ "${'$'}{LODOS_ZERO_COPY:-1}" = 0 ]; }; then
    export MESA_VK_WSI_DEBUG=sw
  else
    unset MESA_VK_WSI_DEBUG
  fi
  export MESA_GLES_VERSION_OVERRIDE=3.0 GDK_GL=gles
  if [ -r /opt/mesa-lodos/lib/libEGL.so.1 ]; then
    export LIBGL_KOPPER_DRI2=1 LIBGL_DRIVERS_PATH=/opt/mesa-lodos/lib
    export LD_LIBRARY_PATH="/opt/mesa-lodos/lib:${'$'}{LD_LIBRARY_PATH:-/usr/lib/aarch64-linux-gnu}"
  fi
  # 12-20 warm A/B scroll fps ngl vs cairo: Game Center 53-74 vs 35, Nautilus 40-46 vs 20 (first ngl run per boot is slower).
  [ -n "${'$'}{LODOS_GSK_RENDERER:-}" ] || export GSK_RENDERER=ngl
fi
# Propagate Xwayland DISPLAY from phoc (separate lodos-init unit) before D-Bus activation update.
if grep -q '^xwayland=true$' /tmp/lodos-desk-phoc.ini 2>/dev/null; then
  xw_i=0
  while [ "${'$'}xw_i" -lt 30 ]; do
    for f in /proc/[0-9]*/cmdline; do
      case "${'$'}(tr '\000' ' ' <"${'$'}f" 2>/dev/null)" in
        */usr/bin/phoc*|phoc*)
          p=${'$'}{f#/proc/}; p=${'$'}{p%/cmdline}
          d=${'$'}(tr '\000' '\n' <"/proc/${'$'}p/environ" 2>/dev/null | sed -n 's/^DISPLAY=//p' | head -n 1)
          if [ -n "${'$'}d" ]; then export DISPLAY="${'$'}d"; break 2; fi
          ;;
      esac
    done
    for s in /tmp/.X11-unix/X[0-9]*; do
      [ -S "${'$'}s" ] && { export DISPLAY=":${'$'}{s##*X}"; break 2; }
    done
    xw_i=${'$'}((xw_i + 1))
    sleep 0.1
  done
fi
dbus-update-activation-environment --all 2>/dev/null || true
gsettings set mobi.phosh.shell favorites "$favs" || gsettings set sm.puri.phosh favorites "$favs" || true
${themeCommands(dark)}
gsettings set org.gnome.desktop.interface icon-theme 'Adwaita' || true
gsettings set org.gnome.desktop.a11y.applications screen-keyboard-enabled true || true
# Turkish system: Turkish keyboard first, English second. Only when no language was chosen yet (the list is empty).
case "${'$'}{LANG:-}" in tr*) case "${'$'}(gsettings get org.gnome.desktop.input-sources sources 2>/dev/null)" in
  "@a(ss) []"|"[]") gsettings set org.gnome.desktop.input-sources sources "[('xkb', 'tr'), ('xkb', 'us')]" || true ;; esac ;; esac
gsettings set sm.puri.phoc scale-to-fit true || true
# Android back (DisplayActivity) -> OSK hide: state file + command FIFO in /run/lodos (= app filesDir/run)
mkdir -p /run/lodos
rm -f /run/lodos/cmd /run/lodos/clip-seen; mkfifo /run/lodos/cmd || true
cat > /tmp/lodos-theme-dark.sh <<'LODOS_THEME'
${themeCommands(true)}
LODOS_THEME
cat > /tmp/lodos-theme-light.sh <<'LODOS_THEME'
${themeCommands(false)}
LODOS_THEME
# One bash for both jobs. Android kills an app's child processes above 32, so every idle helper counts.
( exec bash -c 'exec 3<>/run/lodos/cmd; last=x; while :; do
  if IFS= read -r -t 0.4 line <&3; then case "${'$'}line" in
    osk-hide) busctl --user call sm.puri.OSK0 /sm/puri/OSK0 sm.puri.OSK0 SetVisible b false ;;
    osk-show) busctl --user call sm.puri.OSK0 /sm/puri/OSK0 sm.puri.OSK0 SetVisible b true ;;
    store-install) (${SessionServices.STORE_SCRIPT} >>/tmp/lodos-store-install.log 2>&1 &) ;;
    open-app\ *|pin-app\ *) (${SessionServices.APP_SCRIPT} ${'$'}line >/tmp/lodos-app.log 2>&1 3<&- &) ;;
    clip-out) f="${'$'}HOME/.lodos-clip/linux.txt"; timeout 2 wl-paste --no-newline -t text >"${'$'}f.tmp" 2>/dev/null </dev/null 3<&- && mv -f "${'$'}f.tmp" "${'$'}f" ;;
    theme-dark|theme-light) . "/tmp/lodos-${'$'}line.sh" ;;
  esac; fi
  c="${'$'}HOME/.lodos-clip/android.txt"
  if [ "${'$'}c" -nt /run/lodos/clip-seen ]; then touch /run/lodos/clip-seen; wl-copy <"${'$'}c" 3<&-; fi
  v=${'$'}(busctl --user get-property sm.puri.OSK0 /sm/puri/OSK0 sm.puri.OSK0 Visible 2>/dev/null)
  case "${'$'}v" in *true) n=1;; *) n=0;; esac
  if [ "${'$'}n" != "${'$'}last" ]; then echo "${'$'}n" > /run/lodos/osk-visible.tmp && mv -f /run/lodos/osk-visible.tmp /run/lodos/osk-visible; last="${'$'}n"; fi
done' & )
if command -v lodos-gamecenter >/dev/null 2>&1; then ( (lodos-gamecenter --list >/tmp/lodos-gc-preseed.log 2>&1 || true) & ) fi
${PhoshTopBar.SCRIPT}
if command -v squeekboard >/dev/null; then ( (sleep 4; exec squeekboard) & ) fi
${SessionServices.START_LINE}
${SessionServices.STORE_LINE}
# T659: flatpak icon export links vanish (grey "?" in the grid); re-export when an installed app has no icon link
if command -v flatpak >/dev/null; then (flatpak --user list --app --columns=application 2>/dev/null | while read -r a; do ls ${'$'}HOME/.local/share/flatpak/exports/share/icons/hicolor/*/apps/${'$'}a.* >/dev/null 2>&1 || { echo missing; break; }; done | grep -q missing && flatpak --user repair >>/tmp/lodos-flatpak-repair.log 2>&1) & fi
exec /usr/libexec/phosh --unlocked
"""

        /** T248: GNOME Shell session = rootful Xwayland (client of phoc) + gnome-shell --nested on it. */
        internal fun gnomeShellScript(favs: String, dark: Boolean = true): String = """#!/bin/sh
export XDG_CURRENT_DESKTOP=GNOME XDG_SESSION_DESKTOP=gnome XDG_SESSION_TYPE=wayland
export ADW_DEBUG_COLOR_SCHEME=${adwScheme(dark)}
# WebKit (Epiphany): bwrap sandbox cannot run under proot/Android (no /proc/sys/kernel/overflowuid); no dmabuf GPU path
export WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 WEBKIT_DISABLE_DMABUF_RENDERER=1
$SESSION_GTK_ENV
$SESSION_APP_ENV
export GIO_USE_VOLUME_MONITOR=unix TRACKER_DISABLE=1
# Propagate Xwayland DISPLAY from phoc (separate lodos-init unit) before D-Bus activation update.
if grep -q '^xwayland=true$' /tmp/lodos-desk-phoc.ini 2>/dev/null; then
  xw_i=0
  while [ "${'$'}xw_i" -lt 30 ]; do
    for f in /proc/[0-9]*/cmdline; do
      case "${'$'}(tr '\000' ' ' <"${'$'}f" 2>/dev/null)" in
        */usr/bin/phoc*|phoc*)
          p=${'$'}{f#/proc/}; p=${'$'}{p%/cmdline}
          d=${'$'}(tr '\000' '\n' <"/proc/${'$'}p/environ" 2>/dev/null | sed -n 's/^DISPLAY=//p' | head -n 1)
          if [ -n "${'$'}d" ]; then export DISPLAY="${'$'}d"; break 2; fi
          ;;
      esac
    done
    for s in /tmp/.X11-unix/X[0-9]*; do
      [ -S "${'$'}s" ] && { export DISPLAY=":${'$'}{s##*X}"; break 2; }
    done
    xw_i=${'$'}((xw_i + 1))
    sleep 0.1
  done
fi
dbus-update-activation-environment --all 2>/dev/null || true
gsettings set org.gnome.desktop.screensaver lock-enabled false || true
gsettings set org.gnome.desktop.session idle-delay 0 || true
gsettings set org.gnome.desktop.background picture-uri '${Wallpapers.DEFAULT_LIGHT_URI}' || true
gsettings set org.gnome.desktop.screensaver picture-uri '${Wallpapers.DEFAULT_URI}' || true
gsettings set org.gnome.desktop.background picture-uri-dark '${Wallpapers.DEFAULT_URI}' || true
gsettings set org.gnome.desktop.background picture-options 'zoom' || true
${themeCommands(dark)}
gsettings set org.gnome.desktop.interface icon-theme 'Adwaita' || true
gsettings set org.gnome.shell favorite-apps "$favs" || true
gsettings set org.gnome.shell welcome-dialog-last-shown-version '999' || true
rm -f /tmp/.X11-unix/X7
# no login1 under proot (elogind cannot read the Android cgroup2 mount; setuid dbus helper cannot activate it):
# gnome-shell falls back to its dummy login manager when there is no systemd runtime dir
rm -rf /run/systemd
WAYLAND_DISPLAY=wayland-0 Xwayland :7 -geometry 1220x2712 -noreset >/tmp/lodos-gs-xwayland.log 2>&1 &
for n in $(seq 100); do [ -S /tmp/.X11-unix/X7 ] && break; sleep 0.1; done
exec env -u WAYLAND_DISPLAY DISPLAY=:7 MUTTER_DEBUG_NESTED_OUTPUT_SCALE=3 gnome-shell --nested --wayland --no-x11 --wayland-display=gs-0 >/tmp/lodos-gnome-shell.log 2>&1
"""

        fun start(ctx: Context) {
            val i = Intent(ctx, GuestSessionService::class.java).setAction(ACTION_START)
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
        }

        /** Start a desktop session when DisplayActivity is already the visible host. */
        fun startForDisplay(ctx: Context) {
            val i = Intent(ctx, GuestSessionService::class.java).setAction(ACTION_START)
                .putExtra(EXTRA_DISPLAY_HOST_STARTED, true)
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
        }

        fun startAudioTest(ctx: Context) {
            val i = Intent(ctx, GuestSessionService::class.java).setAction(ACTION_START)
                .putExtra(EXTRA_DEBUG_AUDIO, true)
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
        }

        fun stop(ctx: Context) {
            ctx.startService(Intent(ctx, GuestSessionService::class.java).setAction(ACTION_STOP))
        }

        fun ensureCompositor(ctx: Context) {
            ctx.startService(Intent(ctx, GuestSessionService::class.java).setAction(ACTION_RESTART_COMPOSITOR))
        }

        /** T463: DisplayActivity saw black for too long while the compositor is alive -> full session restart. */
        fun restartSession(ctx: Context) {
            ctx.startService(Intent(ctx, GuestSessionService::class.java).setAction(ACTION_RESTART_SESSION))
        }

        /** Settings switch while a session runs: start (or stop wanting) the store without a session restart. */
        fun setStoreWanted(ctx: Context, wanted: Boolean) {
            val rootfs = File(ctx.filesDir, "rootfs")
            if (!File(rootfs, "etc/debian_version").isFile) return
            SessionServices.setStoreWanted(rootfs, wanted)
            if (wanted) sendCommand(ctx, "store-install")
        }

        /** One line for the command loop of the running session (see mobileShellScript); lost when no session runs. */
        fun sendCommand(ctx: Context, line: String) = Thread({
            runCatching {
                val fd = android.system.Os.open(File(ctx.filesDir, "run/cmd").path, android.system.OsConstants.O_WRONLY or android.system.OsConstants.O_NONBLOCK, 0)
                java.io.FileOutputStream(fd).use { it.write("$line\n".toByteArray()) }
            }.onFailure { Log.w(TAG, "session command failed: ${it.message}") }
        }, "session-cmd").start()

        fun abortGpuClients(ctx: Context) {
            ctx.startService(Intent(ctx, GuestSessionService::class.java).setAction(ACTION_ABORT_GPU_CLIENTS))
        }

        fun hasLiveCompositor(): Boolean = GuestProcessGuard.isLiveCompositor()

        fun hasLiveGuestGpuClients(): Boolean = GuestProcessGuard.hasGuestGpuClient()

        internal fun patchCompositorUnits(
            phocText: String,
            phoshText: String?,
            ahbWlr: Boolean,
        ): Pair<String, String?> {
            var phoc = org.lodos.app.guest.GuestUserSetup.patchPhocUnitForNonRoot(phocText)
            phoc = phoc.lines().filterNot { line ->
                line == "Environment=WLR_SCENE_DISABLE_DIRECT_SCANOUT=1" ||
                    // phoc must see the session's settings: scale-to-fit never reached it, so wide windows left the screen
                    line == "Environment=GSETTINGS_BACKEND=memory" ||
                    line.startsWith("Environment=PANVK_KBASE_SYNC_FILE=") ||
                    line.startsWith("Environment=PANVK_KBASE_GPU_SEMAPHORE_WAITS=") ||
                    line.startsWith("Environment=LODOS_KBASE_GROUP_PRIO=") ||
                    line.startsWith("Environment=PANVK_KBASE_WATCHDOG_S=") ||
                    line.startsWith("Environment=PANVK_KBASE_LOST_EXIT=") ||
                    line.startsWith("Restart=") ||
                    line.startsWith("RestartSec=") ||
                    line.contains("/run/lodos/wayland-0.lock")
            }.joinToString("\n")
            val phocInject = buildString {
                append("[Service]\n")
                append("Restart=always\n")
                append("RestartSec=1\n")
                append("Environment=PANVK_KBASE_SYNC_FILE=eventfd\n")
                // T680: GPU-side semaphore waits deadlocked phoc's CSF subqueues when a new client mapped (1/15 opens)
                append("Environment=PANVK_KBASE_GPU_SEMAPHORE_WAITS=0\n")
                append("Environment=LODOS_KBASE_GROUP_PRIO=HIGH\n")
                // 12-11 freeze: ride out GPU starvation 30 s; if the GPU is really lost, exit -> Restart=always
                append("Environment=PANVK_KBASE_WATCHDOG_S=30\n")
                append("Environment=PANVK_KBASE_LOST_EXIT=1\n")
                if (ahbWlr) append("Environment=WLR_SCENE_DISABLE_DIRECT_SCANOUT=1\n")
                append("ExecStartPre=/bin/sh -c 'rm -f /run/lodos/wayland-0 /run/lodos/wayland-0.lock /tmp/.X0-lock'\n")
            }
            phoc = phoc.replace("[Service]\n", phocInject)

            val phosh = phoshText?.let { raw ->
                val cleaned = raw.lines().filterNot { line ->
                    line.startsWith("Restart=") || line.startsWith("RestartSec=")
                }.joinToString("\n")
                cleaned.replace("[Service]\n", "[Service]\nRestart=always\nRestartSec=1\n")
            }
            return phoc to phosh
        }

        /** The installed unit starts phosh directly; the session needs [mobileShellScript] around it (settings, OSK, sound). */
        internal fun sessionPhoshUnit(installed: String, tz: String, lang: String): String {
            val text = installed.replace("Environment=GSETTINGS_BACKEND=memory\n", "")
                .replace("ExecStart=/usr/libexec/phosh", "ExecStart=/tmp/lodos-phosh-start.sh")
                .lines().filterNot { it.startsWith("Environment=TZ=") || it.startsWith("Environment=LANG=") }.joinToString("\n")
                .replace("[Service]\n", "[Service]\nEnvironment=TZ=$tz\nEnvironment=LANG=$lang\n")
            return patchCompositorUnits("", text, false).second!!
        }
    }

    internal object GuestProcessGuard {
        /** Only the desktop session has this guest path; the terminal and Windows games do not and are left alone. */
        private const val SESSION_MARK = "LODOS_AHB_WSI_SOCK=${DesktopLaunchPlan.GUEST_AHB_WSI_SOCKET}"
        private val GPU_WORKLOAD_TOKENS = listOf(
            "glmark2", "krita", "vkcube", "gtk4-demo", "gimp", "blender",
            "kicad", "wine", "firefox", "libreoffice", "ptyxis", "nautilus",
        )
        private val KEEP_ALIVE_TOKENS = listOf(
            "org.lodos.app", "lodos-init", "phoc", "phosh", "Xwayland",
            "dbus-daemon", "elogind", "squeekboard", "lodos-ime", "proot", "tawcroot",
        )

        private fun isZombie(pidDir: File): Boolean {
            val stat = runCatching { File(pidDir, "stat").readText() }.getOrNull() ?: return true
            val rp = stat.lastIndexOf(')')
            if (rp < 0 || rp + 2 >= stat.length) return false
            return stat[rp + 2] == 'Z'
        }

        private fun readCmdline(pidDir: File): String? =
            runCatching { File(pidDir, "cmdline").readBytes() }.getOrNull()
                ?.takeIf { it.isNotEmpty() }
                ?.let { bytes -> String(bytes, Charsets.UTF_8).replace('\u0000', ' ').trim() }

        private fun hasGuestGpuEnv(pidDir: File): Boolean =
            runCatching { File(pidDir, "environ").readBytes() }.getOrNull()
                ?.let { String(it, Charsets.UTF_8) }
                ?.let { env -> env.contains("VK_ICD_FILENAMES=") || env.contains("GALLIUM_DRIVER=zink") } == true

        fun isLiveCompositor(procDir: File = File("/proc")): Boolean {
            var hasPhoc = false
            var hasPhosh = false
            val dirs = procDir.listFiles() ?: return false
            for (d in dirs) {
                val pid = d.name.toIntOrNull() ?: continue
                if (pid <= 1) continue
                val cmd = readCmdline(d) ?: continue
                if ((cmd.contains("/usr/bin/phoc") || cmd.startsWith("phoc ")) && !isZombie(d)) hasPhoc = true
                if ((cmd.contains("/usr/libexec/phosh") || cmd.startsWith("phosh ")) && !isZombie(d)) hasPhosh = true
                if (hasPhoc && hasPhosh) return true
            }
            return false
        }

        /** Everything of the guest session, also what lost its lodos-init parent: the session environment marks it. */
        fun findSessionPids(procDir: File = File("/proc"), selfPid: Int = Process.myPid()): List<Int> =
            procDir.listFiles().orEmpty().filter { d ->
                val pid = d.name.toIntOrNull() ?: return@filter false
                pid > 1 && pid != selfPid && runCatching { String(File(d, "environ").readBytes(), Charsets.UTF_8) }.getOrDefault("")
                    .split('\u0000').any { it.startsWith(SESSION_MARK) }
            }.map { it.name.toInt() }

        fun findGuestGpuClientPids(procDir: File = File("/proc"), selfPid: Int = Process.myPid()): List<Int> {
            val dirs = procDir.listFiles() ?: return emptyList()
            val out = mutableListOf<Int>()
            for (d in dirs) {
                val pid = d.name.toIntOrNull() ?: continue
                if (pid <= 1 || pid == selfPid) continue
                val cmd = readCmdline(d) ?: continue
                if (KEEP_ALIVE_TOKENS.any { tok -> cmd.contains(tok) }) continue
                if (GPU_WORKLOAD_TOKENS.any { tok -> cmd.contains(tok) } || hasGuestGpuEnv(d)) {
                    if (!isZombie(d)) out += pid
                }
            }
            return out
        }

        fun hasGuestGpuClient(procDir: File = File("/proc"), selfPid: Int = Process.myPid()): Boolean =
            findGuestGpuClientPids(procDir, selfPid).isNotEmpty()
    }

    inner class LocalBinder : Binder() {
        val controller: SessionController get() = this@GuestSessionService.controller
    }

    private val worker = Executors.newSingleThreadExecutor()
    private val audioBridge by lazy {
        AudioBridge(File(filesDir, "run"))
    }
    private val gameLaunchServer by lazy {
        GameLaunchSocketServer(
            context = this,
            socketFile = File(filesDir, "run/${GameLaunchBridge.SOCKET_NAME}"),
            allowedPrefixes = GameLaunchBridge.defaultAllowedPrefixes(filesDir, packageName) + (runCatching { org.lodos.steam.SteamLib.installRoot().trimEnd('/') + "/" }.getOrNull()?.let { listOf(it) } ?: emptyList()),
            onLaunch = { req ->
                if (req.steamAppId > 0) org.lodos.steam.SteamLib.recordLaunch(req.steamAppId)
                val launchIntent = Intent(this, GameActivity::class.java)
                    .putExtra(GameLaunchContract.EXTRA_EXE, req.exe)
                    .putExtra(GameLaunchContract.EXTRA_NAME, req.name)
                    .putExtra(GameLaunchContract.EXTRA_ARGS, req.args.toTypedArray())
                    .putExtra(GameLaunchContract.EXTRA_GAME_PROFILE, req.profileJson)
                    .putExtra(GameLaunchContract.EXTRA_STEAM_APPID, req.steamAppId)
                    .putExtra(GameLaunchContract.EXTRA_ENV, android.os.Bundle().apply {
                        req.env.forEach { (k, v) -> putString(k, v) }
                    })
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                startGame(launchIntent)
            },
            steam = org.lodos.app.launcher.SteamBridge(
                org.lodos.app.launcher.SteamBackendImpl(loginLauncher = ::openSteamLoginToFront),
            ),
        )
    }

    private fun openSteamLoginToFront(): String? {
        android.os.Handler(android.os.Looper.getMainLooper()).post {
            val host = activeDisplayRef?.get()?.takeIf { !it.isFinishing && !it.isDestroyed }
            if (host != null) {
                host.startActivity(
                    Intent(host, org.lodos.app.steam.SteamLoginActivity::class.java)
                        .addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                )
            } else {
                startActivity(
                    Intent(this, org.lodos.app.steam.SteamLoginActivity::class.java)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                )
            }
        }
        return null
    }
    private val guestPathsProvider: () -> org.lodos.app.guest.GuestPaths = {
        org.lodos.app.guest.GuestPaths(
            nativeLibDir = applicationInfo.nativeLibraryDir,
            filesDir = filesDir.absolutePath,
            rootfsDir = File(filesDir, "rootfs").absolutePath,
            runDir = File(filesDir, "run").apply { mkdirs() }.absolutePath,
            tmpDir = File(cacheDir, "proot-tmp").apply { mkdirs() }.absolutePath,
            shmDir = File(filesDir, "shm").apply { mkdirs() }.absolutePath,
        )
    }
    private val guestExtraBindsProvider: () -> List<Pair<String, String>> = {
        listOfNotNull(
            File(filesDir, DesktopLaunchPlan.DISPLAY_DIR_NAME)
                .takeIf { it.isDirectory }
                ?.let { it.absolutePath to DesktopLaunchPlan.GUEST_DISPLAY_DIR },
        )
    }
    private val rootExecServer by lazy {
        org.lodos.app.guest.RootExecSocketServer(
            socketFile = File(filesDir, "run/${org.lodos.app.guest.RootExecProtocol.SOCKET_NAME}"),
            pathsProvider = guestPathsProvider,
            extraBindsProvider = guestExtraBindsProvider,
        )
    }
    // T462: Flatpak bwrap requests from the guest shim (lodos-bwrap) run in a host-side sibling proot.
    private val bwrapSpawnerServer by lazy {
        org.lodos.app.guest.BwrapSpawnerSocketServer(
            socketFile = File(filesDir, "run/${org.lodos.app.guest.BwrapSpawnerSocketServer.SOCKET_NAME}"),
            pathsProvider = guestPathsProvider,
            extraBindsProvider = guestExtraBindsProvider,
        )
    }
    lateinit var controller: SessionController
        private set
    private val listener: (SessionState) -> Unit = { s -> onState(s) }
    @Volatile private var debugAudioTest = false
    @Volatile private var audioTestProcess: GuestProcess? = null
    @Volatile private var provisionProcess: java.lang.Process? = null
    @Volatile private var provisionStopped = false
    @Volatile private var fpsAutoController: FpsAutoController? = null
    // T283: installer progress shared with DisplayActivity through filesDir/run.
    @Volatile private var installProgress = InstallProgress()

    override fun onCreate() {
        super.onCreate()
        controller = SessionController(JvmProcessRunner(), SystemClock(), LogRotator(File(filesDir, "logs")), beforeRestart = {
            // lodos-init was killed from outside (Android's child process limit): its compositor and apps live on,
            // keep the old picture on the screen and count against the limit of the new session.
            killLeftovers("restart")
            startBridges()
        })
        controller.addListener(listener)
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CHANNEL, getString(R.string.session_channel), NotificationManager.IMPORTANCE_LOW))
    }

    /** With the setting on, the desktop closes BEFORE the game starts: both together would pass Android's limit. */
    private fun startGame(launch: Intent) {
        if (!org.lodos.app.settings.LodosSettingsStore(this).read().closeDesktopInGame) return startActivity(launch)
        worker.execute {
            if (controller.state is SessionState.Running) {
                val others = DesktopPause.others(packageName) { d ->
                    runCatching { android.system.Os.stat(d.path).st_uid == Process.myUid() }.getOrDefault(true)
                }
                Log.i(TAG, "GAME_CLOSES_DESKTOP=${others?.isEmpty() == true} others=${others ?: "unknown"}")
                if (others?.isEmpty() == true) {
                    toast(R.string.desktop_closes_for_game)
                    controller.stop()
                    killLeftovers("start of a game")
                    closedForGame = true
                } else toast(R.string.desktop_stays_open)
            }
            startActivity(launch)
        }
    }

    private fun toast(text: Int) {
        android.os.Handler(mainLooper).post { android.widget.Toast.makeText(this, text, android.widget.Toast.LENGTH_LONG).show() }
    }

    private fun killLeftovers(why: String) {
        val left = GuestProcessGuard.findSessionPids()
        left.forEach { runCatching { Process.sendSignal(it, 9) } }
        if (left.isNotEmpty()) Log.w(TAG, "SESSION_LEFTOVERS=${left.size} stopped at the $why")
    }

    override fun onBind(intent: Intent?): IBinder = LocalBinder()

    private var socketRetries = 0
    private var lastStartId = 0

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        val root = rootIntent?.component?.className
        val ends = removalEndsSession(root, provisioning = provisionProcess != null)
        Log.i(TAG, "TASK_REMOVED root=${root?.substringAfterLast('.')} endsSession=$ends")
        // without this the sound went on and the next start found a session without a screen (black)
        if (ends) stop(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        lastStartId = startId
        when (intent?.action) {
            ACTION_STOP -> { stoppedByUser = true; stopProvisioning(); worker.execute {
                audioTestProcess?.terminate()
                audioTestProcess?.waitFor(2_000)
                audioTestProcess = null
                controller.stop()
                fpsAutoController?.stop()
                fpsAutoController = null
                rootExecServer.close()
                bwrapSpawnerServer.close()
                gameLaunchServer.close()
                audioBridge.stop()
                killLeftovers("stop")
                // on the main thread, in order with onStartCommand: LodOS may have been opened again meanwhile
                android.os.Handler(mainLooper).post {
                    if (stoppedByUser) {
                        activeDisplayRef?.get()?.closeIfSessionStopped()
                        stopForeground(STOP_FOREGROUND_REMOVE)
                        stopSelf(lastStartId)
                    }
                }
            } }
            ACTION_ABORT_GPU_CLIENTS -> {
                Thread {
                    val pids = GuestProcessGuard.findGuestGpuClientPids()
                    for (pid in pids) {
                        runCatching { Process.sendSignal(pid, 9) }
                    }
                    Log.w(TAG, "GPU_WATCHDOG: stopped guest GPU client pids=$pids")
                }.start()
            }
            ACTION_RESTART_SESSION -> {
                goForeground(controller.state)
                worker.execute {
                    if (controller.state is SessionState.Running) {
                        Log.w(TAG, "DISPLAY_STALL: black display on a running session; restarting session")
                        controller.stop()
                        runDesktop(debugExternalDisplay = false, displayHostStarted = true)
                    }
                }
            }
            ACTION_RESTART_COMPOSITOR -> {
                goForeground(controller.state)
                worker.execute {
                    // The display is visible but the start gave up waiting for its socket: try again instead of staying black
                    if ((controller.state as? SessionState.Failed)?.reason?.startsWith(SOCKET_TIMEOUT) == true &&
                        !stoppedByUser && socketRetries < 3
                    ) {
                        socketRetries++
                        Log.w(TAG, "display socket was missing; starting the session again ($socketRetries/3)")
                        runDesktop(debugExternalDisplay = false, displayHostStarted = true)
                        return@execute
                    }
                    if (controller.state is SessionState.Running) socketRetries = 0
                    // 12-11: phoc+phosh need a few seconds after (re)start; checking at once restarted the session in a loop
                    var live = GuestProcessGuard.isLiveCompositor()
                    var waited = 0
                    while (!live && waited < 15 && controller.state is SessionState.Running) {
                        Thread.sleep(1000); waited++; live = GuestProcessGuard.isLiveCompositor()
                    }
                    if (controller.state is SessionState.Running && !live) {
                        Log.w(TAG, "compositor dead in running session; restarting session")
                        controller.stop()
                        runDesktop(debugExternalDisplay = false, displayHostStarted = true)
                    }
                }
            }
            else -> {
                debugAudioTest = intent?.getBooleanExtra(EXTRA_DEBUG_AUDIO, false) == true
                val debugExternalDisplay = applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0 &&
                    intent?.getBooleanExtra(EXTRA_DEBUG_EXTERNAL_DISPLAY, false) == true
                goForeground(controller.state)
                stoppedByUser = false
                closedForGame = false
                provisionStopped = false
                worker.execute {
                    if (debugAudioTest) runAudioTest() else runDesktop(
                        debugExternalDisplay,
                        intent?.getBooleanExtra(EXTRA_DISPLAY_HOST_STARTED, false) == true,
                    )
                }
            }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        controller.removeListener(listener)
        stopProvisioning()
        worker.execute { audioTestProcess?.terminate(); audioTestProcess?.waitFor(2_000); controller.stop(); fpsAutoController?.stop(); rootExecServer.close(); bwrapSpawnerServer.close(); gameLaunchServer.close(); audioBridge.stop() }
        worker.shutdown()
        super.onDestroy()
    }

    /** The install runs on [worker] for minutes; a stop must end it from outside, not queue behind it. */
    private fun stopProvisioning() {
        provisionStopped = true
        val p = provisionProcess ?: return
        Thread({ GuestTree(p).stopAll(5000) }, "provision-stop").start()
    }

    fun buildSpec(): GuestSpec {
        return (buildPlan().steps.last() as DesktopLaunchPlan.Step.StartGuest).spec
    }

    private fun buildPlan(): DesktopLaunchPlan {
        val tmp = File(cacheDir, "proot-tmp").apply { mkdirs() }
        val settings = LodosSettingsStore(this).read()
        val tier = LiteMode.classify(AndroidDeviceSpec.read(this))
        val lite = SettingsEnv.liteProfile(settings, tier)
        val deviceEnv = SettingsEnv.toEnv(settings, tier, AndroidDeviceFacts.read(this), java.util.Locale.getDefault().language)
            .filterKeys { it == "LODOS_UI" || it == "LODOS_GPU_DRIVER" || it == "LODOS_OSK" || it == "LODOS_IME" || it == "XKB_DEFAULT_LAYOUT" }
            .toMutableMap()
            .apply { put("LODOS_IME", if (settings.lodosImeEnabled) "1" else "0") } // Android-IME bridge (T166) unfinished: squeekboard is default
        if (deviceEnv["LODOS_GPU_DRIVER"] == "turnip") {
            org.lodos.app.device.TurnipIcd.write(filesDir, applicationInfo.nativeLibraryDir)
        }
        return DesktopLaunchPlan.create(
            filesDir = filesDir.absolutePath,
            nativeLibDir = applicationInfo.nativeLibraryDir,
            lite = lite,
            fgPreset = settings.fgPreset,
            fgSharpness = settings.fgSharpness,
            tmpDir = tmp.absolutePath,
            deviceEnv = deviceEnv,
            extraBinds = imeBinds(applicationInfo.nativeLibraryDir, deviceEnv),
            extraEnvOverride = imeGuestEnv(deviceEnv),
            zeroCopy = settings.zeroCopy,
            prootFastFstat = settings.prootFastFstat,
            fastRunner = settings.fastRunner,
        )
    }

    /** T190/T383: installs the bundled PanVK driver if present and logs the active driver source. Runs on the worker thread. */
    private fun installBundledDriver() {
        val targetDir = File(filesDir, "gpu/panvk")
        val outcome = try {
            org.lodos.app.device.BundledDriverInstaller(
                assetNames = assets.list(org.lodos.app.device.BundledDriverInstaller.ASSET_DIR)?.toList().orEmpty(),
                openAsset = { name -> assets.open("${org.lodos.app.device.BundledDriverInstaller.ASSET_DIR}/$name") },
                targetDir = targetDir,
            ).install()
        } catch (e: java.io.IOException) {
            org.lodos.app.device.BundledDriverInstaller.Outcome.Rejected(e.message ?: "I/O error")
        }
        Log.i(TAG, "bundled PanVK driver: $outcome")
        Log.i(TAG, org.lodos.app.device.BundledDriverInstaller.describe(targetDir))
    }

    /** Copies the APK's patched wlroots (assets/wlr-lodos) to files/gpu/wlr-lodos/lib when its size differs or the APK changed. */
    private fun installBundledWlroots() = installBundledLibs("wlr-lodos", File(filesDir, "gpu/wlr-lodos/lib"))

    /** Without it GTK windows stay empty on PanVK: Debian's Mesa has no Zink EGL without a render node. */
    private fun installBundledMesa() = installBundledLibs("mesa-lodos", File(filesDir, "rootfs/opt/mesa-lodos/lib"))

    /** The desktop's Vulkan driver on Adreno; without it phoc crashes at start. */
    private fun installBundledTurnip() {
        if (!File(org.lodos.app.device.GuestGpuEnv.KGSL_DEVICE).exists()) return
        val rootfs = File(filesDir, "rootfs")
        installBundledLibs("turnip-lodos", File(rootfs, org.lodos.app.device.GuestGpuEnv.TURNIP_GUEST_LIB).parentFile!!)
        runCatching { org.lodos.app.device.TurnipIcd.writeGuest(rootfs) }.onFailure { Log.w(TAG, "Turnip manifest failed", it) }
    }

    /** Copies the libraries of an asset directory once per APK update. An APK built without them installs nothing. */
    private fun installBundledLibs(assetDir: String, dir: File) {
        val names = assets.list(assetDir).orEmpty()
        if (names.isEmpty()) return
        val stamp = File(dir, ".apk-stamp")
        val apkTime = packageManager.getPackageInfo(packageName, 0).lastUpdateTime.toString()
        if (names.all { File(dir, it).isFile } && stamp.isFile && stamp.readText() == apkTime) return
        try {
            dir.mkdirs()
            for (name in names) {
                val tmp = File(dir, "$name.tmp")
                assets.open("$assetDir/$name").use { input -> tmp.outputStream().use { input.copyTo(it) } }
                val magic = ByteArray(4).also { b -> tmp.inputStream().use { it.read(b) } }
                check(magic.contentEquals(byteArrayOf(0x7f, 'E'.code.toByte(), 'L'.code.toByte(), 'F'.code.toByte()))) { "$name is not ELF" }
                check(tmp.renameTo(File(dir, name))) { "rename failed: $name" }
            }
            stamp.writeText(apkTime)
            Log.i(TAG, "bundled $assetDir installed (${names.size} files)")
        } catch (e: Exception) {
            Log.w(TAG, "bundled $assetDir install failed: ${e.message}")
        }
    }

    private fun runDesktop(
        debugExternalDisplay: Boolean = false,
        displayHostStarted: Boolean = false,
    ) {
        try {
            if (displayServerStopped) {
                displayServerStopped = false
                if (controller.state is SessionState.Running) {
                    Log.w(TAG, "the session lost its display server; starting it again")
                    controller.stop()
                    killLeftovers("new display")
                }
            }
            fpsAutoController?.stop()
            fpsAutoController = null
            installProgress = InstallProgress(InstallStage.SETUP, StageStatus.ACTIVE, 0)
            InstallProgressStore.write(this, installProgress)
            installBundledDriver()
            installBundledWlroots()
            installBundledMesa()
            installBundledTurnip()
            val plan = buildPlan()
            val spec = (plan.steps.last() as DesktopLaunchPlan.Step.StartGuest).spec
            val planText = plan.steps.joinToString("\n") { step ->
                when (step) {
                    is DesktopLaunchPlan.Step.InstallSystemdShim -> "InstallSystemdShim(${step.rootfs})"
                    is DesktopLaunchPlan.Step.EnsureRunDir -> "EnsureRunDir(${step.directory})"
                    is DesktopLaunchPlan.Step.StartDisplayActivity -> "StartDisplayActivity(${step.client})"
                    is DesktopLaunchPlan.Step.WaitForSocket -> "WaitForSocket(${step.socket}, ${step.timeoutMs}ms)"
                    is DesktopLaunchPlan.Step.StartGuest -> "StartGuest(${org.lodos.app.guest.GuestLaunch.effectiveCmd(step.spec).joinToString(" ")})"
                }
            }
            val snapshot = org.lodos.app.bugreport.GuestLogTail.launchSnapshot(
                planText, org.lodos.app.guest.GuestLaunch.buildEnv(spec))
            File(filesDir, "logs/desktop-launch.log").apply { parentFile?.mkdirs(); writeText(snapshot) }
            for (step in plan.steps) when (step) {
                is DesktopLaunchPlan.Step.InstallSystemdShim -> {
                    runCatching {
                        org.lodos.app.guest.SystemdUserShim.install(step.rootfs) {
                            try { assets.open(org.lodos.app.guest.SystemdUserShim.ASSET) } catch (_: java.io.FileNotFoundException) { null }
                        }
                    }.onFailure { Log.w(TAG, "systemd-user-shim install failed", it) }
                }
                is DesktopLaunchPlan.Step.EnsureRunDir -> {
                    if (!step.directory.isDirectory && !step.directory.mkdirs()) error("cannot create run directory")
                    File(filesDir, "run").apply {
                        mkdirs()
                        setReadable(false, false); setWritable(false, false); setExecutable(false, false)
                        setReadable(true, true); setWritable(true, true); setExecutable(true, true)
                    }
                    // The visible DisplayActivity creates its Wayland socket while the
                    // service starts. Keep that socket when the activity owns the host.
                    if (!displayHostStarted) {
                        File(step.directory, DesktopLaunchPlan.SOCKET_NAME).delete()
                        File(step.directory, "surface_size").delete()
                    }
                    File(filesDir, "rootfs/tmp/lodos-desk").mkdirs()
                }
                is DesktopLaunchPlan.Step.StartDisplayActivity -> {
                    if (!debugExternalDisplay && !displayHostStarted) {
                        startActivity(Intent(this, DisplayActivity::class.java)
                            .putExtra("client", step.client)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    }
                }
                is DesktopLaunchPlan.Step.WaitForSocket -> {
                    if (!DesktopLaunchPlan.awaitSocket(step.socket, step.timeoutMs)) {
                        controller.fail("$SOCKET_TIMEOUT: ${step.socket.name}")
                        rootExecServer.close()
                        bwrapSpawnerServer.close()
                        gameLaunchServer.close()
                        audioBridge.stop()
                        return
                    }
                    startBridges()
                }
                is DesktopLaunchPlan.Step.StartGuest -> {
                    if (!provisionDesktop(spec.paths)) return
                    removeRetiredApps(spec.paths)
                    linkFlatpakWaylandSocket(File(spec.paths.rootfsDir))
                    installFlatpakHelperWrapper(File(spec.paths.rootfsDir))
                    runCatching {
                        SessionServices.install(File(spec.paths.rootfsDir), assets::open)
                    }.onFailure { Log.w(TAG, "session services install failed", it) }
                    runCatching {
                        SystemIdentity.install(File(spec.paths.rootfsDir), org.lodos.app.device.DeviceNames.read(this),
                            java.util.Locale.getDefault().language == "tr", org.lodos.app.device.DeviceNames.cpuinfo(), assets::open)
                    }.onFailure { Log.w(TAG, "system identity failed", it) }
                    runCatching { TerminalLook.install(File(spec.paths.rootfsDir), assets::open) }
                        .onFailure { Log.w(TAG, "terminal look failed", it) }
                    configureUnlockedPhosh(spec.paths.rootfsDir)
                    if (controller.state is SessionState.Running && !GuestProcessGuard.isLiveCompositor()) {
                        Log.w(TAG, "compositor missing in active session; restarting cleanly")
                        controller.stop()
                        startBridges() // the stop closed them
                    }
                    if (org.lodos.app.guest.GuestLaunch.guestEnv(step.spec)["LODOS_FPS_AUTO"] == "1") {
                        fpsAutoController?.stop()
                        fpsAutoController = FpsAutoController(
                            AndroidThermalSource(this),
                            ThermalFpsGovernor(maxFps = 120),
                            File(filesDir, "run/fps_target"),
                        ).also { it.start() }
                    }
                    SessionServices.setStoreWanted(File(spec.paths.rootfsDir), org.lodos.app.settings.LodosSettingsStore(this).read().flatpakEnabled)
                    File(filesDir, "run/store-progress").delete()
                    controller.start(step.spec)
                    // provisionDesktop() has finished all package work: only the first frame is left
                    publishInstall(installProgress.advance(InstallStage.FIRST_BOOT, 0))
                    installRetiredAppsReplacements(spec.paths)
                    installSessionServicePackages(spec.paths)
                    watchStoreInstall()
                    watchStoreIcon()
                    watchProcessLimit()
                }
            }
        } catch (t: Throwable) {
            Log.e(TAG, "start failed", t)
            controller.fail("desktop start: ${t.message ?: t.javaClass.simpleName}")
            rootExecServer.close()
            gameLaunchServer.close()
            audioBridge.stop()
        }
    }

    /** Host side of sound, game launches, sudo and flatpak. Stopping a session closes them; each start is a no-op while open. */
    private fun startBridges() {
        audioBridge.start()
        runCatching { (application as org.lodos.app.LodosApp).startMicrophone() }.onFailure { Log.w(TAG, "microphone start failed", it) }
        runCatching { gameLaunchServer.start() }.onFailure { Log.w(TAG, "game launch bridge start failed: ${it.message}") }
        runCatching { rootExecServer.start() }.onFailure { Log.w(TAG, "root-exec bridge start failed: ${it.message}") }
        runCatching { bwrapSpawnerServer.start() }.onFailure { Log.w(TAG, "bwrap spawner start failed: ${it.message}") }
    }

    /** First install: packages, init and units of the desktop. False = failed or stopped; the session must not start. */
    private fun provisionDesktop(paths: org.lodos.app.guest.GuestPaths): Boolean {
        val rootfs = File(paths.rootfsDir)
        if (!File(rootfs, "etc/debian_version").isFile) return true
        if (!DesktopProvisioner.needsRun(rootfs)) {
            val apk = packageManager.getPackageInfo(packageName, 0).lastUpdateTime.toString()
            runCatching { DesktopProvisioner.refreshRuntime(rootfs, File(applicationInfo.nativeLibraryDir), apk) }
                .onSuccess { if (it) Log.i(TAG, "desktop runtime updated from the APK") }
                .onFailure { Log.w(TAG, "desktop runtime update failed", it) }
            return true
        }
        val log = File(filesDir, "logs/desktop-provision.log").apply { parentFile?.mkdirs(); writeText("") }
        val error = DesktopProvisioner.run(
            rootfs, File(applicationInfo.nativeLibraryDir),
            runStep = { step, onLine ->
                val spec = org.lodos.app.guest.GuestLaunch.setupSpec(
                    paths = paths.copy(sdcard = null), cmd = listOf("/bin/sh", "-c", step.script))
                val pb = ProcessBuilder(org.lodos.app.guest.GuestLaunch.buildArgv(spec)).redirectErrorStream(true)
                pb.environment().remove(org.lodos.app.guest.GuestLaunch.PROOT_FAST_FSTAT_ENV)
                pb.environment().putAll(org.lodos.app.guest.GuestLaunch.hostEnv(spec))
                val p = pb.start()
                provisionProcess = p
                if (provisionStopped) GuestTree(p).stopAll(5000)
                java.io.FileOutputStream(log, true).bufferedWriter().use { out ->
                    out.appendLine("== ${step.name}")
                    p.inputStream.bufferedReader().forEachLine { out.appendLine(it); onLine(it) }
                }
                val rc = p.waitFor()
                Log.i(TAG, "desktop provision ${step.name} rc=$rc")
                if (provisionStopped) error("stopped")
                rc
            },
            onProgress = { percent, detail ->
                val next = installProgress.advance(InstallStage.DESKTOP, percent, detail)
                if (next != installProgress) publishInstall(next)
            },
        )
        provisionProcess = null
        if (error == null) return true
        Log.e(TAG, "desktop provision failed: $error")
        controller.fail(error)
        return false
    }

    private fun publishInstall(progress: InstallProgress) {
        installProgress = progress
        InstallProgressStore.write(this, progress)
    }

    /**
     * T667: flatpak refuses to start an app when its session helper is not setuid
     * ("The permission of the setuid helper is not correct"), so every flatpak app (Bazaar,
     * KiCad...) dies right after the grid icon is tapped. The setuid bit does not survive on
     * the phone's filesystem (dpkg/apt and the flatpak sandbox drop it), so it is restored
     * before every flatpak call: /usr/bin/flatpak becomes a wrapper that fixes the helper
     * and execs the real binary.
     */
    private fun installFlatpakHelperWrapper(rootfs: File) {
        val real = File(rootfs, "usr/bin/flatpak")
        val bin = File(rootfs, "usr/bin/flatpak.bin")
        val helper = File(rootfs, "usr/libexec/flatpak-session-helper")
        if (!real.isFile || !helper.isFile) return
        // 12-21: accounts-daemon needs root, so its activation fails (Spawn.PermissionsInvalid) and flatpak's
        // parental-controls check aborts every install. Without the .service file the bus answers ServiceUnknown,
        // which flatpak skips. Replaces the old fake DBUS_SYSTEM_BUS_ADDRESS (that made installs fail "Could not connect").
        val accounts = File(rootfs, "usr/share/dbus-1/system-services/org.freedesktop.Accounts.service")
        if (accounts.isFile) runCatching { accounts.renameTo(File(accounts.path + ".lodos-disabled")) }
        // 12-21: apps installed from Bazaar before FLATPAK_BINARY was set export Exec=/app/bin/flatpak -> hidden in the grid
        File(rootfs, "home/lodos/.local/share/flatpak/app").listFiles()?.forEach { app ->
            listOf("applications", "dbus-1/services").forEach { sub ->
                File(app, "current/active/export/share/$sub").listFiles()?.forEach { f ->
                    runCatching {
                        val t = f.readText()
                        if ("/app/bin/flatpak " in t) f.writeText(t.replace("/app/bin/flatpak ", "/usr/bin/flatpak "))
                    }
                }
            }
        }
        val wrapperText = "#!/bin/sh\n" +
            "# T667: flatpak needs a setuid session helper or it refuses to run any app\n" +
            "chmod 4755 /usr/libexec/flatpak-session-helper 2>/dev/null\n" +
            "exec /usr/bin/flatpak.bin \"\$@\"\n"
        // only (re)wrap the real binary; a dpkg upgrade puts the new one back at /usr/bin/flatpak
        // only copy a real ELF binary: an older wrapper text must never overwrite flatpak.bin (exec loop)
        val isScript = runCatching { real.inputStream().use { it.read() == '#'.code } }.getOrDefault(false)
        if (!isScript && real.readText() != wrapperText) {
            runCatching { real.copyTo(bin, overwrite = true) }
                .onFailure { Log.w(TAG, "flatpak binary copy failed", it); return }
        }
        runCatching {
            bin.setExecutable(true, false)
            bin.setReadable(true, false)
            real.writeText(wrapperText)
            real.setExecutable(true, false)
            real.setReadable(true, false)
            ensureFlatpakHelperPerms(rootfs)
        }.onFailure { Log.w(TAG, "flatpak wrapper install failed", it) }
    }

    /**
     * T667: flatpak refuses to start an app when its session helper is not setuid
     * ("The permission of the setuid helper is not correct"), so every flatpak app (Bazaar,
     * KiCad...) dies right after the grid icon is tapped. dpkg drops the setuid bit again on
     * every (re)install -> set it here, at every session start.
     */
    private fun ensureFlatpakHelperPerms(rootfs: File) {
        val helper = File(rootfs, "usr/libexec/flatpak-session-helper")
        if (!helper.isFile) return
        runCatching { Os.chmod(helper.absolutePath, 0x9ed) } // 04755
            .onFailure { Log.w(TAG, "flatpak session helper chmod failed", it) }
    }

    /**
     * T667: flatpak looks for the Wayland socket in $XDG_RUNTIME_DIR (/run/user/1000) of the
     * session user. The LodOS session keeps its socket in /run/lodos, so flatpak apps found no
     * display at all ("wayland-0" relative to a runtime dir without it) -> link it.
     */
    private fun linkFlatpakWaylandSocket(rootfs: File) {
        val dir = File(rootfs, "run/user/1000")
        if (!dir.isDirectory && !dir.mkdirs()) return
        val link = File(dir, "wayland-0")
        runCatching {
            Files.deleteIfExists(link.toPath())
            Files.createSymbolicLink(link.toPath(), Paths.get("${org.lodos.app.guest.GuestLaunch.GUEST_RUN}/wayland-0"))
        }.onFailure { Log.w(TAG, "flatpak wayland socket link failed", it) }
    }

    /** T456: purge retired apps once on already-provisioned rootfs trees (fast, offline-safe). */
    private fun removeRetiredApps(paths: org.lodos.app.guest.GuestPaths) {
        if (!org.lodos.app.guest.RetiredApps.needsRun(File(paths.rootfsDir))) return
        runCatching {
            val spec = org.lodos.app.guest.GuestLaunch.setupSpec(
                paths = paths.copy(sdcard = null),
                cmd = listOf("/bin/sh", "-c", org.lodos.app.guest.RetiredApps.purgeScript()),
                extraEnv = mapOf("DEBIAN_FRONTEND" to "noninteractive"),
            )
            val log = File(filesDir, "logs/retired-apps-purge.log").apply { parentFile?.mkdirs() }
            val pb = ProcessBuilder(org.lodos.app.guest.GuestLaunch.buildArgv(spec))
                .redirectErrorStream(true)
                .redirectOutput(log)
            pb.environment().remove(org.lodos.app.guest.GuestLaunch.PROOT_FAST_FSTAT_ENV)
            pb.environment().putAll(org.lodos.app.guest.GuestLaunch.hostEnv(spec))
            val p = pb.start()
            if (!p.waitFor(30, java.util.concurrent.TimeUnit.SECONDS)) {
                GuestTree(p).stopAll(5000)
                Log.w(TAG, "retired apps purge timed out; retrying next start")
            } else {
                Log.i(TAG, "retired apps purge rc=${p.exitValue()}")
            }
        }.onFailure { Log.w(TAG, "retired apps purge failed", it) }
    }

    /** T456: install replacement apps in background after desktop is up (once per start, never blocking StartGuest). */
    private fun installRetiredAppsReplacements(paths: org.lodos.app.guest.GuestPaths) {
        val rootfs = File(paths.rootfsDir)
        val needsInstall = !org.lodos.app.guest.RetiredApps.needsRun(rootfs)
        val alreadyAttempted = File(rootfs, org.lodos.app.guest.RetiredApps.INSTALL_ATTEMPTED_STAMP).isFile
        if (!needsInstall || alreadyAttempted) return

        // Run in background worker thread; never waitFor() so it never blocks StartGuest
        worker.execute {
            runCatching {
                val spec = org.lodos.app.guest.GuestLaunch.setupSpec(
                    paths = paths.copy(sdcard = null),
                    cmd = listOf("/bin/sh", "-c", org.lodos.app.guest.RetiredApps.installScript()),
                    extraEnv = mapOf("DEBIAN_FRONTEND" to "noninteractive"),
                )
                val log = File(filesDir, "logs/retired-apps-install.log").apply { parentFile?.mkdirs() }
                val pb = ProcessBuilder(org.lodos.app.guest.GuestLaunch.buildArgv(spec))
                    .redirectErrorStream(true)
                    .redirectOutput(log)
                pb.environment().remove(org.lodos.app.guest.GuestLaunch.PROOT_FAST_FSTAT_ENV)
                pb.environment().putAll(org.lodos.app.guest.GuestLaunch.hostEnv(spec))
                val p = pb.start()
                // Do NOT waitFor: let the process run in background; install script writes INSTALL_STAMP on success
                // and INSTALL_ATTEMPTED_STAMP; check logs later to confirm completion.
                Log.i(TAG, "retired apps install started in background; check logs for rc")
            }.onFailure { Log.w(TAG, "retired apps install start failed", it) }
        }
    }

    @Volatile private var storeWatch: Thread? = null

    /** Android notification with the store's progress, from the file the guest installer writes. Ends with the session. */
    private fun watchStoreInstall() {
        if (storeWatch?.isAlive == true) return
        storeWatch = Thread({
            val nm = getSystemService(NotificationManager::class.java)
            val file = File(filesDir, "run/store-progress")
            var shown: Pair<String, Int>? = null
            while (controller.state.isActive) {
                val now = runCatching { SessionServices.parseStoreProgress(file.readText()) }.getOrNull()
                if (now != null && now != shown) {
                    val first = shown == null
                    shown = now
                    when (now.first) {
                        "running" -> nm.notify(STORE_NOTIF_ID, storeNotification(getString(R.string.store_progress_running, now.second), now.second))
                        "waiting" -> nm.notify(STORE_NOTIF_ID, storeNotification(getString(R.string.store_progress_waiting, now.second), now.second))
                        "done" -> if (first) nm.cancel(STORE_NOTIF_ID) else nm.notify(STORE_NOTIF_ID, storeNotification(getString(R.string.store_progress_done), null))
                        else -> nm.cancel(STORE_NOTIF_ID)
                    }
                }
                Thread.sleep(2000)
            }
            if (shown?.first != "done") nm.cancel(STORE_NOTIF_ID)
        }, "store-progress").apply { isDaemon = true; start() }
    }

    private var storeIconWatch: android.os.FileObserver? = null

    /** "Install the store" in the desktop's app list opens the store card of the settings. */
    private fun watchStoreIcon() {
        val run = File(filesDir, "run")
        storeIconWatch?.stopWatching()
        storeIconWatch = object : android.os.FileObserver(run, CLOSE_WRITE) {
            override fun onEvent(event: Int, path: String?) {
                if (path != SessionServices.STORE_OPEN) return
                File(run, path).delete()
                startActivity(Intent(this@GuestSessionService, org.lodos.app.settings.SettingsActivity::class.java)
                    .putExtra(org.lodos.app.settings.SettingsActivity.EXTRA_STORE, true).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }
        }.also { it.startWatching() }
    }

    @Volatile private var limitWatch: Thread? = null

    /** Warns before Android starts to kill programs of the desktop (see [ProcessLimit]). Ends with the session. */
    private fun watchProcessLimit() {
        if (limitWatch?.isAlive == true) return
        limitWatch = Thread({
            val nm = getSystemService(NotificationManager::class.java)
            var shown = false
            var last = -1
            while (controller.state.isActive) {
                val limited = ProcessLimit.state(this) != ProcessLimit.State.NO_LIMIT
                val n = if (limited) ProcessLimit.count(packageName) else 0
                if (limited && n != last) { last = n; Log.i(TAG, "CHILD_PROCESSES=$n") }
                when (ProcessLimit.warning(n, shown)) {
                    true -> { shown = true; nm.notify(LIMIT_NOTIF_ID, limitNotification(n)) }
                    false -> { shown = false; nm.cancel(LIMIT_NOTIF_ID) }
                    null -> Unit
                }
                Thread.sleep(3000)
            }
            nm.cancel(LIMIT_NOTIF_ID)
        }, "process-limit").apply { isDaemon = true; start() }
    }

    private fun limitNotification(count: Int): Notification {
        val text = getString(R.string.limit_warning, count, ProcessLimit.LIMIT)
        if (Build.VERSION.SDK_INT >= 26) getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(LIMIT_CHANNEL, getString(R.string.limit_channel), NotificationManager.IMPORTANCE_HIGH))
        val open = android.app.PendingIntent.getActivity(this, 0, Intent(this, org.lodos.app.onboarding.ProcessLimitActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), android.app.PendingIntent.FLAG_IMMUTABLE)
        return Notification.Builder(this, LIMIT_CHANNEL).setSmallIcon(R.drawable.ic_lodos_mono).setContentTitle(getString(R.string.limit_warning_title))
            .setContentText(text).setStyle(Notification.BigTextStyle().bigText(text)).setContentIntent(open).setAutoCancel(true).build()
    }

    private fun storeNotification(text: String, percent: Int?): Notification =
        Notification.Builder(this, CHANNEL).setSmallIcon(R.drawable.ic_lodos_mono).setContentTitle(getString(R.string.store_title))
            .setContentText(text).setStyle(Notification.BigTextStyle().bigText(text)).setOnlyAlertOnce(true).setOngoing(percent != null)
            .apply { if (percent != null) setProgress(100, percent, false) }.build()

    /** Sound/keyring/portal packages for rootfs trees without them, in the background; used from the next session start. */
    private fun installSessionServicePackages(paths: org.lodos.app.guest.GuestPaths) {
        if (!SessionServices.needsPackages(File(paths.rootfsDir))) return
        worker.execute {
            runCatching {
                val spec = org.lodos.app.guest.GuestLaunch.setupSpec(
                    paths = paths.copy(sdcard = null),
                    cmd = listOf("/bin/sh", "-c", SessionServices.packagesScript()),
                )
                val pb = ProcessBuilder(org.lodos.app.guest.GuestLaunch.buildArgv(spec))
                    .redirectErrorStream(true)
                    .redirectOutput(File(filesDir, "logs/session-services-install.log").apply { parentFile?.mkdirs() })
                pb.environment().remove(org.lodos.app.guest.GuestLaunch.PROOT_FAST_FSTAT_ENV)
                pb.environment().putAll(org.lodos.app.guest.GuestLaunch.hostEnv(spec))
                pb.start()
            }.onFailure { Log.w(TAG, "session service packages install failed to start", it) }
        }
    }

    /** Android already provides the device lock screen; keep the guest shell directly usable. */
    private fun configureUnlockedPhosh(rootfsPath: String) {
        val rootfs = File(rootfsPath)
        runCatching {
            org.lodos.app.guest.SystemctlShim.install(rootfs) { assets.open(org.lodos.app.guest.SystemctlShim.ASSET) }
        }.onFailure { Log.w(TAG, "systemctl shim install failed", it) }
        runCatching { installWallpapers(rootfs) }.onFailure { Log.w(TAG, "wallpaper install failed", it) }
        // T248: alt session mode (default phosh). Marker file: files/session-mode = gnome-shell
        val gnomeMode = runCatching { File(filesDir, "session-mode").readText().trim() == "gnome-shell" }.getOrDefault(false)
        val hasXwayland = !gnomeMode && File(rootfs, "usr/bin/Xwayland").isFile
        if (hasXwayland) {
            File(rootfs, "tmp").listFiles { f -> f.name.startsWith(".X") && f.name.endsWith("-lock") }?.forEach { it.delete() }
            File(rootfs, "tmp/.X11-unix").listFiles()?.forEach { it.delete() }
        }
        // T246: regenerate phoc output config every start (was stale from first provisioning:
        // wrong mode + scale=1 -> tiny UI). Scale from Android density, see CompositorIni.
        runCatching {
            val dm = android.util.DisplayMetrics()
            val dmgr = getSystemService(android.hardware.display.DisplayManager::class.java)
            @Suppress("DEPRECATION")
            dmgr.getDisplay(android.view.Display.DEFAULT_DISPLAY).getRealMetrics(dm)
            // T281/T292/T448: use the exact SurfaceView pixel size (recorded by DisplayActivity)
            // so phoc mode, lodos-wl output, and touch coordinates share one 1:1 coordinate space.
            val profile = org.lodos.app.device.DeviceClass.classify(AndroidDeviceFacts.read(this))
            val surfaceSize = File(filesDir, "${DesktopLaunchPlan.DISPLAY_DIR_NAME}/surface_size")
                .takeIf { it.isFile }?.readText()?.trim()?.split('x')
                ?.takeIf { it.size == 2 }
                ?.let { parts ->
                    val sw = parts[0].toIntOrNull(); val sh = parts[1].toIntOrNull()
                    if (sw != null && sh != null && sw > 0 && sh > 0) sw to sh else null
                }
            val (w, h) = surfaceSize ?: org.lodos.app.device.DisplayOrientation.size(profile, dm.widthPixels, dm.heightPixels)
            runCatching { selectWallpaper(rootfs, w, h) }.onFailure { Log.w(TAG, "wallpaper select failed", it) }
            File(rootfs, "tmp/lodos-desk-phoc.ini").apply {
                parentFile?.mkdirs()
                writeText(CompositorIni.render(w, h, dm.densityDpi, profile, xwayland = hasXwayland).let { ini ->
                    // T248: gnome-shell mode runs Xwayland at physical size; mutter scales the UI itself
                    if (gnomeMode) ini.replace(Regex("scale=\\d+"), "scale=1") else ini
                })
            }
        }.onFailure { Log.w(TAG, "phoc.ini regen failed", it) }
        // T347: idempotently ensure non-root desktop user lodos (uid/gid 1000, HOME=/home/lodos) exists on upgrade.
        runCatching { org.lodos.app.guest.GuestUserSetup.ensureLodosUser(rootfs) }
            .onFailure { Log.w(TAG, "lodos user setup failed", it) }
        // T459: ensure guest hostname is "lodos" and sudo/pkexec shims replace /usr/bin/sudo.
        runCatching { org.lodos.app.guest.GuestUserSetup.ensureHostname(rootfs) }
            .onFailure { Log.w(TAG, "hostname setup failed", it) }
        runCatching { installSudoShimIntoRootfs(rootfs) }
            .onFailure { Log.w(TAG, "sudo shim install failed", it) }
        runCatching { installBwrapShimIntoRootfs(rootfs) }
            .onFailure { Log.w(TAG, "bwrap shim install failed", it) }
        // T254/T347: Turkish XDG dirs in /home/lodos; Android sees them through HomeDocumentsProvider
        runCatching { HomeLinks.apply(File(rootfs, "home/lodos")); org.lodos.app.storage.HomeDocumentsProvider.rootsChanged(this) }
            .onFailure { Log.w(TAG, "home dirs setup failed", it) }
        // T500: Linux<->Android text clipboard helper (wl-clipboard in guest, autostart entry)
        runCatching { ClipboardBridge.installGuest(rootfs) }
            .onFailure { Log.w(TAG, "clipboard bridge setup failed", it) }
        runCatching { installGameCenterIntoRootfs(rootfs) }
            .onFailure { Log.w(TAG, "gamecenter install failed", it) }
        // T246: GNOME-like home: favorites limited to apps present in the guest
        val wanted = listOf(
            "org.lodos.GameCenter", "io.github.kolunmi.Bazaar", "org.lodos.StoreInstaller",
            "org.gnome.Nautilus", "firefox-esr", "org.gnome.Console",
            "org.xfce.mousepad", "org.gnome.Settings",
        )
        // Bazaar is a flatpak: its .desktop lives in the flatpak exports, not /usr/share
        val appDirs = listOf("usr/share/applications", "usr/local/share/applications", "home/lodos/.local/share/flatpak/exports/share/applications", "var/lib/flatpak/exports/share/applications")
        val favs = wanted.filter { id -> appDirs.any { File(rootfs, "$it/$id.desktop").isFile } }
            .joinToString(", ", "[", "]") { "'$it.desktop'" }
        val tz = java.util.TimeZone.getDefault().id.takeIf { it.matches(Regex("[A-Za-z0-9_+/-]+")) && File(rootfs, "usr/share/zoneinfo/$it").isFile } ?: "UTC"
        // locale-archive is a tawcroot hardlink token (symlink to "tawcroot:link:N") on the host side: isFile misses it
        val archive = File(rootfs, "usr/lib/locale/locale-archive").toPath()
        val lang = if (java.util.Locale.getDefault().language == "tr" &&
            java.nio.file.Files.exists(archive, java.nio.file.LinkOption.NOFOLLOW_LINKS)) "tr_TR.UTF-8" else "C.UTF-8"
        // T248: alt session mode (default phosh). Marker file: files/session-mode = gnome-shell
        // (computed earlier for CompositorIni)
        // Terminal opens with a short fastfetch; its look comes from SystemIdentity
        runCatching {
            val line = "[ -n \"${'$'}PS1\" ] && command -v fastfetch >/dev/null && fastfetch # lodos"
            for (homeRel in listOf("home/lodos", "root")) {
                val rc = File(rootfs, "$homeRel/.bashrc")
                rc.parentFile?.mkdirs()
                if (!(rc.takeIf { it.isFile }?.readText() ?: "").contains("fastfetch # lodos")) rc.appendText("\n$line\n")
            }
        }.onFailure { Log.w(TAG, "fastfetch setup failed", it) }
        // T344/T347: elogind exits under uid 1000; drop hard elogind/login1 gating from lodos-phoc.service.
        // T453: restart phoc/phosh automatically, clean stale sockets, keep phoc HIGH without KCPU sync_file.
        val phocUnit = File(rootfs, "etc/systemd/system/lodos-phoc.service")
        val phoshUnit = File(rootfs, "etc/systemd/system/lodos-phosh.service")
        if (phocUnit.isFile) {
            val ahbWlr = LodosSettingsStore(this).read().zeroCopy &&
                File(filesDir, "gpu/wlr-lodos/lib").isDirectory
            val (patchedPhoc, _) = patchCompositorUnits(phocUnit.readText(), null, ahbWlr)
            phocUnit.writeText(patchedPhoc)
        }
        val script = File(rootfs, "tmp/lodos-phosh-start.sh")
        script.parentFile?.mkdirs()
        val dark = (resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK) ==
            android.content.res.Configuration.UI_MODE_NIGHT_YES
        script.writeText(if (gnomeMode) gnomeShellScript(favs, dark) else mobileShellScript(favs, dark))
        script.setExecutable(true, false)
        script.setReadable(true, false)
        if (phoshUnit.isFile) {
            phoshUnit.writeText(sessionPhoshUnit(phoshUnit.readText(), tz, lang))
        }
    }

    /** Bundled Altair wallpapers -> guest; listed in GNOME Settings. Copies only when missing or changed in size. */
    private fun installWallpapers(rootfs: File) {
        for (theme in Wallpapers.THEMES) for (v in Wallpapers.VARIANTS) {
            val asset = "${Wallpapers.ASSET_DIR}/${Wallpapers.assetName(v, theme)}"
            val dest = File(rootfs, "${Wallpapers.GUEST_DIR}/${Wallpapers.assetName(v, theme)}")
            val len = runCatching { assets.openFd(asset).use { it.length } }.getOrDefault(-1L)
            if (!dest.isFile || dest.length() != len) copyAssetToRootfs(asset, dest, executable = false)
        }
        File(rootfs, Wallpapers.PROPERTIES).apply {
            parentFile?.apply { mkdirs(); setReadable(true, false); setExecutable(true, false) }
            val xml = Wallpapers.propertiesXml()
            if (!isFile || readText() != xml) writeText(xml)
            setReadable(true, false)
        }
        File(rootfs, Wallpapers.LEGACY_SVG).delete()
    }

    /** Point default.jpg at the variant drawn for this output's aspect (portrait phone, tablet, landscape). */
    private fun selectWallpaper(rootfs: File, width: Int, height: Int) {
        val variant = Wallpapers.variantFor(width, height)
        for ((theme, target) in listOf("dark" to Wallpapers.DEFAULT, "light" to Wallpapers.DEFAULT_LIGHT)) {
            val src = File(rootfs, "${Wallpapers.GUEST_DIR}/${Wallpapers.assetName(variant, theme)}")
            val dest = File(rootfs, target)
            if (src.isFile && (!dest.isFile || dest.length() != src.length())) {
                src.copyTo(dest, overwrite = true)
                dest.setReadable(true, false)
            }
        }
    }

    private fun copyAssetToRootfs(assetPath: String, dest: File, executable: Boolean) {
        dest.parentFile?.let { p ->
            p.mkdirs()
            p.setReadable(true, false)
            p.setExecutable(true, false)
        }
        assets.open(assetPath).use { input ->
            dest.outputStream().use { output -> input.copyTo(output) }
        }
        dest.setReadable(true, false)
        if (executable) dest.setExecutable(true, false)
    }

    /** Sync bundled guest/sudo shim into /usr/local/bin/{sudo,pkexec} and drop /usr/bin/sudo. */
    private fun installSudoShimIntoRootfs(rootfs: File) {
        copyAssetToRootfs("sudo/sudo", File(rootfs, "usr/local/bin/sudo"), executable = true)
        copyAssetToRootfs("sudo/sudo", File(rootfs, "usr/local/bin/pkexec"), executable = true)
        File(rootfs, "usr/bin/sudo").takeIf { it.exists() }?.delete()
        File(rootfs, "usr/bin/pkexec").takeIf { it.exists() }?.delete()
    }

    /** T462: guest lodos-bwrap (DroidDeck client) + socket path read by it; FLATPAK_BWRAP env in GuestLaunch. */
    private fun installBwrapShimIntoRootfs(rootfs: File) {
        copyAssetToRootfs("flatpak/droiddeck-bwrap", File(rootfs, "usr/local/bin/lodos-bwrap"), executable = true)
        copyAssetToRootfs("flatpak/droiddeck-bwrap", File(rootfs, org.lodos.app.guest.BwrapSpawnerSocketServer.SANDBOX_SHIM.trimStart('/')), executable = true)
        File(rootfs, "etc/lodos/bwrap-spawner.sock").apply {
            parentFile?.mkdirs()
            writeText("${org.lodos.app.guest.GuestLaunch.GUEST_RUN}/${org.lodos.app.guest.BwrapSpawnerSocketServer.SOCKET_NAME}\n")
        }
    }

    /** Sync bundled guest/gamecenter files from APK assets into the guest rootfs. */
    private fun installGameCenterIntoRootfs(rootfs: File) {
        val pkgDir = File(rootfs, "opt/lodos-gamecenter/lodos_gamecenter")
        pkgDir.parentFile?.apply { mkdirs(); setReadable(true, false); setExecutable(true, false) }
        pkgDir.apply { mkdirs(); setReadable(true, false); setExecutable(true, false) }
        assets.list("gamecenter/lodos_gamecenter")?.forEach { name ->
            if (name.endsWith(".py")) {
                copyAssetToRootfs("gamecenter/lodos_gamecenter/$name", File(pkgDir, name), executable = false)
            }
        }
        copyAssetToRootfs("gamecenter/lodos-gamecenter", File(rootfs, "usr/local/bin/lodos-gamecenter"), executable = true)
        copyAssetToRootfs("gamecenter/lodos-launch-game", File(rootfs, "usr/local/bin/lodos-launch-game"), executable = true)
        copyAssetToRootfs("gamecenter/lodos-pin-android", File(rootfs, "usr/local/bin/lodos-pin-android"), executable = true)
        copyAssetToRootfs(
            "gamecenter/data/org.lodos.GameCenter.desktop",
            File(rootfs, "usr/share/applications/org.lodos.GameCenter.desktop"),
            executable = false,
        )
        copyAssetToRootfs(
            "gamecenter/data/org.lodos.GameCenter.svg",
            File(rootfs, "usr/share/icons/hicolor/scalable/apps/org.lodos.GameCenter.svg"),
            executable = false,
        )
        // Drop stale icon-theme.cache so GTK/phosh rescans hicolor/scalable/apps for the icon.
        File(rootfs, "usr/share/icons/hicolor/icon-theme.cache").delete()
    }

    private fun runAudioTest() {
        try {
            val runDir = File(filesDir, "run").apply { mkdirs() }
            audioBridge.start()
            val rootfs = File(filesDir, "rootfs")
            val guestTmp = File(rootfs, "tmp").apply { mkdirs() }
            val audioStart = File(guestTmp, "T087-audio-start.sh")
            audioStart.writeText(assets.open("audio-start.sh").bufferedReader().use { it.readText() }.replace("--log-level=warn", "--log-level=debug"))
            audioStart.setExecutable(true, false)
            audioStart.setReadable(true, false)
            val audioTestScript = File(guestTmp, "T087-audio-test.sh")
            audioTestScript.outputStream().use { assets.open("audio-test.sh").copyTo(it) }
            audioTestScript.setReadable(true, false)
            val pulseConfig = File(rootfs, "usr/share/lodos/pulse-lodos.pa").apply { parentFile?.mkdirs() }
            pulseConfig.outputStream().use { assets.open("pulse-lodos.pa").copyTo(it) }
            pulseConfig.setReadable(true, false)
            pulseConfig.parentFile?.apply { setReadable(true, false); setExecutable(true, false) }
            File(guestTmp, "T087-pulse.log").writeText("")
            val testCommand = """
                set -e
                mkdir -p /etc/apt/apt.conf.d
                printf '%s\n' 'APT::Sandbox::User "root";' 'APT::Install-Recommends "false";' > /etc/apt/apt.conf.d/01lodos
                export DEBIAN_FRONTEND=noninteractive
                missing=""
                for p in pulseaudio pulseaudio-utils sox; do
                  dpkg -s "${'$'}p" 2>/dev/null | grep -q '^Status: install ok installed' || missing="${'$'}missing ${'$'}p"
                done
                if [ -n "${'$'}missing" ]; then apt-get update -q; apt-get install -y -q --no-install-recommends ${'$'}missing; apt-get clean; fi
                exec /bin/bash /tmp/T087-audio-test.sh
            """.trimIndent()
            val paths = org.lodos.app.guest.GuestPaths(
                nativeLibDir = applicationInfo.nativeLibraryDir,
                filesDir = filesDir.absolutePath,
                rootfsDir = rootfs.absolutePath,
                runDir = runDir.absolutePath,
                tmpDir = File(cacheDir, "proot-tmp").apply { mkdirs() }.absolutePath,
                shmDir = File(filesDir, "shm").apply { mkdirs() }.absolutePath,
            )
            val spec = GuestSpec(
                paths = paths,
                cmd = listOf("/bin/bash", "-lc", testCommand),
                prootFastFstat = false,
                identity = org.lodos.app.guest.GuestIdentity.ROOT,
            )
            val argv = org.lodos.app.guest.GuestLaunch.buildArgv(spec)
            val env = org.lodos.app.guest.GuestLaunch.buildEnv(spec)
            val guestLog = File(filesDir, "logs/T087-audio-guest.log")
            guestLog.writeText("")
            audioTestProcess = JvmProcessRunner().start(argv, env, guestLog) { code ->
                Log.i(TAG, "audio test guest exited code=$code")
                val pulseLog = File(rootfs, "tmp/T087-pulse.log").takeIf { it.isFile }?.readText()?.takeLast(1000).orEmpty()
                if (pulseLog.isNotBlank()) Log.i(TAG, "audio guest pulse: ${pulseLog.replace('\n', '|')}")
                audioBridge.stop()
            }
        } catch (t: Throwable) {
            Log.e(TAG, "audio test start failed", t)
            audioBridge.stop()
        }
    }

    private fun onState(s: SessionState) {
        Log.i(TAG, "state=$s pid=${Process.myPid()}")
        if (s is SessionState.Stopped || s is SessionState.Failed) {
            fpsAutoController?.stop()
            fpsAutoController = null
            rootExecServer.close()
            gameLaunchServer.close()
            audioBridge.stop()
            if (s is SessionState.Failed) publishInstall(installProgress.fail(s.reason))
            return
        }
        getSystemService(NotificationManager::class.java).notify(NOTIF_ID, notification(s))
    }

    // Merged manifest declares foregroundServiceType=specialUse (checked in build/intermediates); lint still flags it.
    @SuppressLint("ForegroundServiceType")
    private fun goForeground(s: SessionState) {
        val n = notification(s)
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIF_ID, n)
        }
    }

    private fun notification(s: SessionState): Notification {
        val stopPi = PendingIntent.getService(
            this, 1, Intent(this, GuestSessionService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_lodos_mono)
            .setContentTitle(getString(R.string.app_name))
            .setContentText(getString(SessionUiModel.from(s).statusRes))
            .setOngoing(true)
            .addAction(Notification.Action.Builder(null, getString(R.string.session_stop), stopPi).build())
            .build()
    }
}
