# systemd1 shim smoke test (T301, T-C)

Target: patched `third_party/src/systemd-user-shim` (branch `lodos/t299-start-transient-setenv`, HEAD `1588821` (0001-0003 applied); adds `StartTransientUnit` scope stub + `SetEnvironment`). Release build on host.
Script: `scripts/test-systemd-shim.sh`. Runs under `dbus-run-session` (private bus, address checked not under `/run/user`). Shim stopped by saved pid; no pattern kills (R78).
Scope: PC only, host private bus. Guest throwaway rootfs (T-C original spec) not done here.

## Result: ALL PASS (rc 0)

| Call | Reply / behaviour | Result |
|---|---|---|
| name `org.freedesktop.systemd1` claimed | yes | PASS |
| `GetUnit('nope.service')` | `org.freedesktop.systemd1.Error.NoSuchUnit` (T304, patch 0002; was stub path before) | PASS |
| `StartUnit('nope.service')` | `FileNotFound` | PASS |
| `StartUnit('lodos-smoke.service','replace')` | job path; spawns `/bin/sleep 300` as child of shim | PASS |
| `GetUnit('lodos-smoke.service')` | unit object path, active | PASS |
| `StartTransientUnit('lodos-smoke-tr.scope',…)` | job path, no process | PASS |
| `SetEnvironment(['LODOS_T301=1'])` | empty reply | PASS |
| `ResetFailed()` (T307, patch 0003, no-op) | empty reply | PASS |
| `UnsetAndSetEnvironment(['LODOS_T301'], ['LODOS_T307=ok'])` (T307) | empty reply | PASS |
| `Properties.Get` / `GetAll` Manager `Version`, `Features` (T307) | string | PASS |
| `SetEnvironment` value reaches a unit spawned by `StartUnit` (T307; fixture writes `$LODOS_T307`) | unit sees `ok` | PASS |
| `StopUnit('lodos-smoke.service')` | SIGTERM, child exits gracefully, child gone | PASS |

## Gaps vs gnome-session / flatpak needs (from docs/research/systemd1-dbus-shim.md §table)

Still missing or not verified:
- `GetUnit` NoSuchUnit for absent units: DONE T304 (patch 0002). Transient scopes are not tracked, so GetUnit on a scope from StartTransientUnit now returns NoSuchUnit (open).
- `Manager.ResetFailed()`: DONE T307 (patch 0003), no-op (failed state not tracked).
- `Manager.UnsetAndSetEnvironment`: DONE T307 (patch 0003).
- `Manager.Get/GetAll` on `Version`, `Features`: DONE T307 (patch 0003).
- `SetEnvironment` stored value reaching spawned units: DONE T307 (patch 0003); unit `Environment=` overrides it.
- `Unit.PropertiesChanged` signal on state change: not tested.
- `Subscribe`/`Unsubscribe`: not tested (no-op ok).
- `JobRemoved` signal emission: code path exists; not asserted by this script.

## Notes
- Shim logs `GetUnit` for unknown names as `active=false` at DEBUG.
- Smoke script does not assert signals; add a `dbus-monitor` check in a follow-up if needed.
