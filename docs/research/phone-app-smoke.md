# T454 phone app smoke (desktop .desktop apps, phosh session)

Tool: `scripts/phone-app-smoke.sh` (session up like the user; each visible app launched alone under the session env, WAYLAND_DEBUG=client; PASS = xdg toplevel commit seen and process alive after `SMOKE_WAIT` s, default 8).
Skipped per coordinator (T456 removes them): foot, foot-server, footclient, org.gnome.Calculator, org.gnome.clocks, org.gnome.Epiphany (Web). Not an app: sm.puri.OSK0 (phosh keyboard).

## Run 1 (8 s window, cold shader/cache per app)

| app | result | reason |
|---|---|---|
| org.gnome.Console | OK | |
| org.gnome.Nautilus | OK | |
| org.gnome.TextEditor | OK | |
| org.gtk.Demo4 | OK | |
| org.gtk.PrintEditor4 | OK | |
| org.gtk.WidgetFactory4 | OK | |
| org.gnome.Settings | FAIL | maps, then abort (rc 134) in cc-display-panel: `Monitor at WL-1 has no modes?` -> `cc_display_settings_rebuild_ui: assertion failed: (modes)`; also `update_luminance` CRITICAL. No `org.gnome.Mutter.DisplayConfig` provider in the session (phosh/phoc does not implement it; no mutter in rootfs). |
| org.gtk.gtk4.NodeEditor | FAIL (8 s) | slow start: no toplevel within 8 s. OK with 25 s window (run 2). |
| org.kde.krita | FAIL | Qt6 `could not connect to display`, plugin list has no wayland plugin: guest has no qt6-wayland (`platforms/` = linuxfb, minimal, offscreen, vkkhrdisplay, xcb only). |
| org.lodos.GameCenter | FAIL (8 s) | slow start (python/GTK4 import): no toplevel within 8 s. OK with 25 s window (run 2). |

APP_OK=9 counted Epiphany (now skipped), APP_FAIL=5 (Epiphany, Settings, NodeEditor, Krita, GameCenter). Epiphany's failure was `dbus-proxy` launch failure (flatpak-style), now out of scope.

## Run 2 (25 s window, subset)

| app | result |
|---|---|
| org.gtk.gtk4.NodeEditor | OK |
| org.kde.krita | FAIL (unchanged, see above) |
| org.lodos.GameCenter | OK |

## Root causes / status

- **Settings (gnome-control-center)**: display panel needs `org.gnome.Mutter.DisplayConfig`; absent in phosh session -> assertion abort after the window maps (looks like "spinner then wallpaper" to the user). Generic fix needs a DisplayConfig provider (phoc does not expose one). **Not fixed; needs a decision** (ship a minimal DisplayConfig service fed from wl_output, or hide the display panel).
- **Krita**: needs `qt6-wayland` in the guest rootfs (Qt6 wayland platform plugin). Candidate fix: add `qt6-wayland` to `DESKTOP_APPS_PACKAGES` in `ProbeActivity.kt` and re-run the desktop-apps probe. **Not applied/verified on phone in this attempt.**
- **NodeEditor, GameCenter**: not broken; first GTK4 start on this GPU path takes more than 8 s with a cold cache. Accept's 8 s rule counts them as failing. Options: report launch-to-map time instead of a fixed window, or keep the cache warm between launches.
- Calculator/Clocks/Web/foot: removed by T456, not tested or fixed.

## Acceptance (orch/accept/T454.sh)

Not met: Settings still aborts, Krita still fails, 2 slow starts fail the 8 s window. Acceptance would need all 10 remaining apps OK (`APP_OK >= 10`, `APP_FAIL = 0`).
