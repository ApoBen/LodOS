# systemd1 shim: consumers seen in the PC phosh session (T308)

Run: `scripts/pc-systemd-shim-session.sh` (SHIM_SESSION=FAIL, SHIM_PROBE=PASS).
Build: static x86_64 musl `build/systemd-user-shim-x86_64` (`ARCH=x86_64 scripts/build-systemd-shim.sh`), installed as in `SystemdUserShim.kt`: `/usr/local/bin/systemd-user-shim` + `/usr/share/dbus-1/services/org.freedesktop.systemd1.service` (`Exec=/usr/local/bin/systemd-user-shim`, no args).
Logs: `build/T308-shim-phosh.log` (guest stderr, shim at `RUST_LOG=systemd_user_shim=debug,zbus=info`), `build/T308-dbus-monitor.log` (session bus), `build/T308-probe.log`, screenshot `docs/screens/T308-shim-phosh.png`.

## Verdict
- Phosh session comes up under the shim-enabled session bus (nested phoc, phosh, screenshot).
- **Phosh makes 0 `org.freedesktop.systemd1` calls.** The shim is never dbus-activated in the session (0 request lines, 0 activation lines, 0 systemd1 method_call messages in the monitor).
- Cause: the guest has no `gnome-session` (`/usr/bin/gnome-session` absent). `scripts/pc-phosh-session.sh` runs `phoc -E phosh` directly under `dbus-run-session`, so the only systemd1 clients are gnome-session / gnome-shell paths that are not in this session. The shim has no consumer yet.
- Standalone probe (separate guest session bus, `busctl --user call ... GetUnit s nope.service`): the shim activates and answers `Unit nope.service not loaded.` (the NoSuchUnit path, patch 0002). So the binary and service file work on the guest bus; the gap is the consumer, not the shim.

## Session bus traffic (T308-dbus-monitor.log)
Only non-systemd services were activated (`StartServiceByName`): ScreenSaver, org.gnome.Calls, org.gnome.SessionManager, SettingsDaemon.{Color,Power,Rfkill}, org.gtk.Settings, org.mobian_project.CallAudio, org.sigxcpu.Feedback. Phosh warnings in the same log (no `.service` file, not a shim problem): `org.a11y.Bus`, `sm.puri.OSK0`, `org.gnome.SessionManager`, `org.gnome.Calls`.

## systemd1 calls expected from gnome-session (research: systemd1-dbus-shim.md §gnome-session) vs shim
| call | expected from | shim (built tree) | seen in PC phosh session |
|---|---|---|---|
| `Manager.GetUnit(s)` | gnome-session leader-systemd.c | yes; NoSuchUnit for unknown (0002) | no |
| `Unit.ActiveState` / PropertiesChanged | leader-systemd.c | yes (unit export) | no |
| `Manager.StartUnit(s,s)` | leader, gnome-session-ctl | yes; JobRemoved | no |
| `Manager.StopUnit` / `RestartUnit` | gnome-session-ctl (`dbus.service`) | yes | no |
| `Manager.StartTransientUnit` (scopes) | libgnome-desktop app scopes | stub, no process; scopes not tracked by GetUnit | no |
| `Manager.SetEnvironment(as)` | gsm-util.c | yes (0001) | no |
| `Manager.UnsetAndSetEnvironment` | gsm-util.c | present in tree (0003 area) | no |
| `Manager.ResetFailed` | leader | yes (no-op) | no |
| `Manager.Subscribe` / `Unsubscribe` | shell, leader | yes (no-op) | no |
| `Manager.LoadUnit` | — | stub object path | no |
| `Manager.Version` / `Features` props | some clients | yes | no |

Unimplemented or known gaps (feed the next patch task): transient scopes not tracked (GetUnit on a scope returns NoSuchUnit); environment from SetEnvironment not yet applied to spawned units; broken unit files read as unknown; no device test of the activated shim under a real session client.

## Next
1. Add gnome-session to the PC guest (`pc-guest.sh setup` package list) and run `gnome-session --session=phosh`-style startup under the same shim session; re-run `scripts/pc-systemd-shim-session.sh` for the consumer verdict.
2. Then re-derive this table from the monitor log (member names per destination `org.freedesktop.systemd1`).
