# systemd-user-shim patches

- Upstream: https://github.com/glaulher/systemd-user-shim
- Pinned commit: `de32c7883fbc8a22c07085bdcad0e20000c4b156` (main, "adopt GPL-3.0")
- License: GPL-3.0-or-later

## 0001-dbus-add-StartTransientUnit-scope-stub-and-SetEnviro.patch

What: Adds `org.freedesktop.systemd1.Manager.StartTransientUnit` as a stub that accepts only `.scope` units, spawns no process, and emits `JobRemoved` with result `done`. Adds `SetEnvironment(as)` which validates each `KEY=VALUE` assignment (non-empty key) and stores the pairs on the manager. Stored variables are not yet applied to spawned units.
Why: Both methods are part of the systemd1 Manager interface that session clients use but the shim lacked (docs/research/systemd1-dbus-shim.md §5, T-B). Not yet reproduced against a real GNOME/Flatpak session; that is T-C.
Test: `cargo test` in the pinned tree: existing tests pass, plus `test_parse_assignment` (split on first `=`, empty value allowed, rejects missing or empty key) and `test_manager_environment_starts_empty`.
Upstreamable: yes; the methods are part of the public systemd1 Manager API and the Open items before upstreaming: applying the manager environment to spawned services, and tracking transient scopes so `GetUnit` reports them.

## 0002-getunit-return-nosuchunit-for-unknown-units.patch

What: `Manager.GetUnit` returns `org.freedesktop.systemd1.Error.NoSuchUnit` (new `SystemdError` D-Bus error enum) when the unit has no unit file in the search path and is not supervised. Known units still get an object path. `LoadUnit` keeps the stub object path. Shared export logic moved to `Manager::export_unit`.
Why: gnome-session expects `NoSuchUnit` from GetUnit for absent units; the stub made absent units look present (docs/research/systemd1-shim-smoke.md gaps). Applies on top of 0001.
Test: `cargo test` in the pinned tree (new `test_unknown_unit_is_not_known`); `scripts/test-systemd-shim.sh` asserts NoSuchUnit for `nope.service` and object path for a known, not-running fixture.
Upstreamable: yes; NoSuchUnit is the public systemd1 error contract. Open: transient scopes are not tracked, so GetUnit on a scope from StartTransientUnit returns NoSuchUnit; a broken unit file also reads as unknown.

## 0003-systemd1-ResetFailed-UnsetAndSetEnvironment-Version-.patch

What: Adds `Manager.ResetFailed()` (no-op: failed state is not tracked), `Manager.UnsetAndSetEnvironment(as, as)` (unsets names, then sets validated `KEY=VALUE` pairs; nothing changes on an invalid assignment), and the read-only Manager properties `Version` (crate version) and `Features` (empty), served via `org.freedesktop.DBus.Properties.Get/GetAll`. `SetEnvironment` values are now passed to services spawned by `StartUnit`/`RestartUnit` through the new `Supervisor::start_service_with_env`; the unit's own `Environment=` overrides them. `start_service` keeps its signature.
Why: docs/research/systemd1-shim-smoke.md gaps: ResetFailed, UnsetAndSetEnvironment and Manager properties were untested, and SetEnvironment was stored but never reached units. gnome-session and flatpak call these. Applies on top of 0002.
Test: `cargo test --release` in the pinned tree (`test_unset_and_set_environment`, `test_reset_failed_is_noop`, `test_manager_env_reaches_unit_and_unit_env_overrides`); `scripts/test-systemd-shim.sh` asserts ResetFailed, UnsetAndSetEnvironment, Properties.Get on Version/Features, and that a fixture unit sees a SetEnvironment variable.
Upstreamable: yes; these are public systemd1 Manager API members and the manager environment semantics (manager env first, unit Environment= wins) match systemd. Open: `Features` is empty, and ResetFailed has nothing to reset until failure state is tracked.

## 0004-startunit-requested-target-without-unit-file-fails.patch

What: `Manager.StartUnit` now returns `org.freedesktop.DBus.Error.FileNotFound` when the requested unit is a `.target` with no unit file on the search path. Unknown `.target` dependencies in an activation plan are still tolerated (logged as "Virtual target ... marked as reached"). Applies on top of 0003.
Why: the shim reported success for any unknown target, so gnome-session 48 (`main.c`, `gsm_util_start_systemd_unit`) believed systemd had started `gnome-session-wayland@phosh.target`, ran `systemd_leader_run()` and blocked forever on a FIFO no leader would ever open; phosh never started. Real systemd returns "Unit X not found" for a target without a unit file, after which gnome-session logs "Falling back to non-systemd startup procedure" and starts the session itself. Reproduced with `scripts/pc-systemd-shim-session.sh` on the PC guest (nested phoc + phosh, dbus-activated shim).
Test: `scripts/test-systemd-shim.sh` now asserts `StartUnit("nope.target")` -> FileNotFound; `scripts/pc-systemd-shim-session.sh` asserts the phosh session comes up with >=1 systemd1 call (SHIM_SESSION=PASS, 31 shim request lines, 32 systemd1 messages in the session-bus monitor).
Upstreamable: yes; `StartUnit` on a non-existent unit is a systemd error path, and failing is strictly closer to systemd than the old unconditional success. Open: a target that does have a unit file still only gets "reached" without executing its services, so such a caller would still wait for a leader the shim does not spawn.

## 0005-systemd1-track-transient-scopes-listunits-killunit.patch

What: `StartTransientUnit` now registers the `.scope` in the manager (name -> description). `GetUnit` on it returns the unit object path with `ActiveState=active`/`SubState=running` (`UnitInterface` gains an `is_transient` flag), `ListUnits` lists tracked scopes plus supervised services as `a(ssssssouso)` rows, and `StopUnit`/`KillUnit` remove a tracked scope. `KillUnit` on a supervised service sends the requested signal to its main PID; a scope has no process, so it is only untracked. Applies on top of 0004.
Why: gnome-session creates one app scope per launched application (`StartTransientUnit`, 23 in the T308 phosh session) but the shim kept no record, so `GetUnit`/`StopUnit` on `app-gnome-*.scope` answered `NoSuchUnit` and the scopes never appeared in `ListUnits` (docs/research/systemd1-shim-consumers.md gap 2). Clients that query or stop their own scopes now see them.
Test: `cargo test --release` in the pinned tree (`test_transient_scope_is_tracked_and_removed`, `test_transient_unit_interface_reports_active`); `scripts/test-systemd-shim.sh` asserts `GetUnit` on a started scope returns an object path with `ActiveState=active`, `ListUnits` contains it, `KillUnit` and `StopUnit` make a following `GetUnit` return `NoSuchUnit`, and the stopped scope disappears from `ListUnits`.
Upstreamable: yes; tracking transient scopes and the `ListUnits`/`KillUnit` Manager members are public systemd1 behaviour. Open: no cgroup/process is created for a scope and no `UnitNew`/`UnitRemoved`/`PropertiesChanged` signals are emitted yet; `ListUnits` description falls back to the unit name because the `Description` property from `StartTransientUnit` is not read.

