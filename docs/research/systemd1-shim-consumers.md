# systemd1 shim: consumers seen in the PC phosh session (T308)

Run: `scripts/pc-systemd-shim-session.sh` -> `SHIM_SESSION=PASS calls=31 msgs=32`, `SHIM_PROBE=PASS`.
Build: static x86_64 musl `build/systemd-user-shim-x86_64` (`ARCH=x86_64 scripts/build-systemd-shim.sh`), installed as in `SystemdUserShim.kt`: `/usr/local/bin/systemd-user-shim` + `/usr/share/dbus-1/services/org.freedesktop.systemd1.service` (`Exec=/usr/local/bin/systemd-user-shim`, no args).
Session: `scripts/pc-phosh-session.sh` runs `phoc -E "gnome-session --session=phosh"` (guest has `gnome-session-bin`) under `dbus-run-session`, on the T042/T045 nested-phoc setup (guest system dbus + elogind).
Logs: `build/T308-shim-phosh.log` (guest stderr, shim at `RUST_LOG=systemd_user_shim=debug,zbus=info`), `build/T308-dbus-monitor.log` (session bus), `build/T308-probe.log`, screenshot `docs/screens/T308-shim-phosh.png`.

## Verdict
- **gnome-session is the real systemd1 consumer and the shim is dbus-activated by it** (0 calls when phosh was started directly, 32 systemd1 messages now).
- gnome-session probes its session target, gets `NoSuchUnit` from `GetUnit`, then `StartUnit` fails with `FileNotFound` (patch 0004; the shim used to fake success), logs `Falling back to non-systemd startup procedure due to error: ... Unit 'gnome-session-wayland@phosh.target' not found`, and starts phosh itself. Phosh reaches `Phosh ready`, the nested session is up and the screenshot is taken.
- So the shim does not yet *manage* a GNOME session (no unit loader / leader), but it no longer blocks one: the fallback path is clean and the session works.
- Standalone probe on a fresh guest session bus (`GetUnit(nope.service)`) still answers `Unit nope.service not loaded.` (NoSuchUnit, patch 0002).

## systemd1 calls actually made (T308-dbus-monitor.log)
| call | count | caller / unit | shim result |
|---|---|---|---|
| `Manager.UnsetAndSetEnvironment(as,as)` | 1 | gnome-session `gsm_util_export_user_environment` (DISPLAY, XAUTHORITY, WAYLAND_DISPLAY, WAYLAND_SOCKET, GNOME_* ...) | accepted (0003) |
| `Manager.GetUnit(s)` | 1 | gnome-session `gsm_util_systemd_unit_is_active("gnome-session-wayland@phosh.target")` | `NoSuchUnit` (0002) |
| `Manager.ResetFailed()` | 1 | gnome-session before starting the session | no-op (0003) |
| `Manager.StartUnit(s,s)` | 1 | gnome-session `gnome-session-wayland@phosh.target` mode `fail` | `FileNotFound` (0004) -> gnome-session falls back |
| `Manager.SetEnvironment(as)` | 3 | gnome-session: `GNOME_DESKTOP_SESSION_ID=this-is-deprecated`, `XDG_MENU_PREFIX=gnome-`, `SESSION_MANAGER=...` | stored (0001/0003) |
| `Manager.StartTransientUnit(...)` | 23 | gnome-session app scopes: `app-gnome-mobi.phosh.Shell-<pid>.scope`, 16 `app-gnome-org.gnome.SettingsDaemon.*.scope`, `xdg-user-dirs`, `pulseaudio`, `sm.puri.OSK0`, `xdg-user-dirs-kde` | scope stub: job path + `JobRemoved(done)`, no process spawned (0001) |
| `Manager.Subscribe()` | 1 | gnome-shell/phosh | no-op (0003) |
| `Manager.StopUnit(s,s)` | 2 | gsd-sharing: `gnome-user-share-webdav.service`, `rygel.service` (not loaded) | success + `JobRemoved(done)` (no unit state) |
| `Manager.JobRemoved(u,o,s,s)` signal | 27 | shim -> gnome-session, one per `StartUnit`/`StartTransientUnit`/`StopUnit` | emitted |

Not called in this session: `LoadUnit`, `RestartUnit`, `Unsubscribe`, `Version`/`Features` properties, unit-object `Properties.Get` (`ActiveState` was never queried because `GetUnit` already failed).

## Unimplemented / gaps (feed the next patch task)
1. **No unit loading or execution for a requested target.** `StartUnit` on a target with a unit file only marks it "reached" and returns a job; no service is started, so a caller that expects systemd to own the session (gnome-session `systemd_leader_run`) would still block. This is the reason gnome-session falls back today. Next step if the hybrid directive wants systemd-owned sessions: load unit files, start `Wants=`/`Requires=` services, and provide the leader FIFO/`sd_notify` contract.
   - Status (T311, patch 0006): unit loading + `Wants=`/`Requires=` service start for targets with a unit file is done (Type=simple/oneshot; dbus/notify run like simple; reached targets report `ActiveState=active`). Still open: leader FIFO / `sd_notify` readiness, oneshot completion wait.
2. **`StartTransientUnit` is a stub**: returns a job and `JobRemoved(done)` but does not create a scope/cgroup or spawn anything; `GetUnit` on those scopes returns `NoSuchUnit`. gnome-session issues one per app it launches (23 here) and does not depend on the scope existing, so apps still start.
3. **`StopUnit`/`ResetFailed` are unconditional**: `StopUnit` on `gnome-user-share-webdav.service`/`rygel.service` (not loaded) reports success; no failed-unit state is tracked.
4. **`Subscribe` is a no-op**: no `UnitNew`/`JobNew`/`PropertiesChanged` signals are ever emitted; clients that wait for them would hang.
5. `SetEnvironment` values are stored and applied only to services the shim itself spawns (none in this session), not to apps gnome-session launches.

## Next
1. If a systemd-owned session is wanted: implement unit loading + target activation (gap 1) and re-run this script; expect `StartUnit` to return a job that actually starts `gnome-session-wayland@phosh.service`.
2. Track transient scopes (gap 2) so `GetUnit`/`StopUnit` work on the `app-gnome-*.scope` units gnome-session creates.
3. Re-derive this table from the monitor after each patch (`grep 'destination=org.freedesktop.systemd1' build/T308-dbus-monitor.log`).
