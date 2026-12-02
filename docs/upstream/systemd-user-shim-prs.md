<!-- Send-ready PR drafts for https://github.com/glaulher/systemd-user-shim
     DO NOT push or open PRs/issues until the user approves each PR. -->

# Upstream PR Drafts: `glaulher/systemd-user-shim`

- **Upstream repository:** `https://github.com/glaulher/systemd-user-shim`
- **Upstream `main` checked:** `de32c7883fbc8a22c07085bdcad0e20000c4b156` (`chore(license): adopt GNU General Public License v3.0 (GPL-3.0-or-later)`)
- **Checked on:** 2026-12-02
- **License:** GPL-3.0-or-later (no `CONTRIBUTING.md`, CLA, or DCO requirement in repo; follow conventional commit titles, `cargo fmt`, `cargo clippy -- -D warnings`, and tests in `tests/`)

---

## Rebase / `git am` Check on Upstream `main` (`de32c78`)

Full series `0001..0007` applied sequentially via `git am` onto a clean clone of upstream `main`:

| Patch | Status | Conflicts | PR Group |
|---|---|---|---|
| `0001-dbus-add-StartTransientUnit-scope-stub-and-SetEnviro.patch` | `APPLIES=yes` | none | `PR-1: manager-env-and-getunit` |
| `0002-getunit-return-nosuchunit-for-unknown-units.patch` | `APPLIES=yes` | none | `PR-1: manager-env-and-getunit` |
| `0003-systemd1-ResetFailed-UnsetAndSetEnvironment-Version-.patch` | `APPLIES=yes` | none | `PR-1: manager-env-and-getunit` |
| `0004-startunit-requested-target-without-unit-file-fails.patch` | `APPLIES=yes` | none | `PR-3: target-activation-search-path` |
| `0005-systemd1-track-transient-scopes-listunits-killunit.patch` | `APPLIES=yes` | none | `PR-2: transient-scopes-list-kill` |
| `0006-startunit-start-target-wants-requires-track-targets.patch` | `APPLIES=yes` | none | `PR-3: target-activation-search-path` |
| `0007-systemd1-job-signals-oneshot-wait-remain-after-exit.patch` | `APPLIES=yes` | none | `PR-4: job-signals-oneshot-remain` |

Re-ordered stack check (`PR-1` -> `PR-2` -> `PR-3` -> `PR-4`, i.e. `0001`, `0002`, `0003`, `0005`, `0004`, `0006`, `0007`): every patch also applies cleanly (`APPLIES=yes`, zero conflicts). `0004` also applies standalone on `main` (`APPLIES=yes`).

### Full-Stack Verification (`main` + `0001..0007`)

- `cargo test`: **PASS** — 35 passed, 0 failed (`tests/manager_test.rs`: 14 passed; `tests/supervisor_test.rs`: 7 passed; `tests/unit_test.rs`: 14 passed; doc-tests: 0).
- `cargo clippy --all-targets -- -D warnings`: **PASS** (0 warnings).
- `cargo fmt --check`: 8 minor formatting diffs (see pre-send checklist below).

### Pre-Send Checklist for Coordinator (before creating branches / PRs)

1. Rewrite commit author/committer metadata to the user's Git identity (local patches carry placeholder author headers).
2. Run `cargo fmt` on each PR branch so `cargo fmt --check` passes (upstream README documents `cargo fmt --check` and `cargo clippy -- -D warnings`).
3. Sanitize internal test fixture identifiers before pushing (replace internal prefixes like `t304-`, `t307-`, `t311-`, `t317-`, `lodos-` in test unit names and temp dirs with generic names such as `absent.service`, `env-test.service`, `app-test.scope`, `target-a.target`, `oneshot-ok.service`), and remove the internal `// shortcut:` note on `reset_failed`.
4. Optional clean split between PR-1 and PR-2: `0001` adds both `SetEnvironment` and the initial `.scope`-only `StartTransientUnit` stub, while `0005` adds transient scope tracking. Moving the `StartTransientUnit` hunk from `0001` into `PR-2` makes `PR-1` strictly environment + `GetUnit` + `ResetFailed` + properties and `PR-2` strictly transient scopes + `ListUnits`/`KillUnit` (no interim stub in `PR-1`). Both orderings apply cleanly.
5. Wait for explicit user approval before pushing any branch or opening any PR.

---

## PR-1: `manager-env-and-getunit`

- **Base:** `main` (`de32c78`)
- **Patches:**
  - `0001-dbus-add-StartTransientUnit-scope-stub-and-SetEnviro.patch` (`APPLIES=yes`)
  - `0002-getunit-return-nosuchunit-for-unknown-units.patch` (`APPLIES=yes`)
  - `0003-systemd1-ResetFailed-UnsetAndSetEnvironment-Version-.patch` (`APPLIES=yes`)
- **Apply status on `main`:** `APPLIES=yes` (all 3 apply cleanly with no conflicts)
- **`cargo test` on `main` + PR-1:** PASS — 21 passed, 0 failed (`manager_test`: 7, `supervisor_test`: 4, `unit_test`: 10)

### Title

`feat(dbus): add manager environment methods, GetUnit NoSuchUnit, ResetFailed, and Version/Features properties`

### Body

```markdown
## What
- Implement `Manager.SetEnvironment(as)` and `Manager.UnsetAndSetEnvironment(as, as)`:
  - Validate `KEY=VALUE` assignments (non-empty key; `UnsetAndSetEnvironment` validates all assignments before mutating state).
  - Pass manager-level environment variables to spawned services via `Supervisor::start_service_with_env`, with unit-level `Environment=` taking precedence (`start_service` keeps its existing signature).
- Return `org.freedesktop.systemd1.Error.NoSuchUnit` (via a new `SystemdError` D-Bus error enum) from `Manager.GetUnit` when a unit has neither a unit file in the search path nor an active supervised process. `LoadUnit` retains its existing behavior via a shared `Manager::export_unit` helper.
- Add `Manager.ResetFailed()` (no-op until failed unit state is tracked) and read-only `Version` / `Features` Manager properties served over `org.freedesktop.DBus.Properties`.
- Add `Manager.StartTransientUnit` accepting `.scope` units (minimal entrypoint; full scope tracking follows in a separate PR).

## Why
Desktop session managers and sandbox launchers (such as `gnome-session` and Flatpak) rely on these `org.freedesktop.systemd1.Manager` members during session startup:
- `SetEnvironment` / `UnsetAndSetEnvironment` propagate session variables (`WAYLAND_DISPLAY`, `DISPLAY`, `XDG_CURRENT_DESKTOP`, etc.) to user services started later.
- `GetUnit` returning `NoSuchUnit` for absent units lets clients distinguish missing units from loaded ones instead of receiving a stub object path.
- `ResetFailed`, `Version`, and `Features` are queried during session initialization.

## Testing
- Added unit and integration tests in `tests/manager_test.rs` and `tests/supervisor_test.rs`:
  - `test_parse_assignment`
  - `test_manager_environment_starts_empty`
  - `test_unknown_unit_is_not_known`
  - `test_unset_and_set_environment`
  - `test_reset_failed_is_noop`
  - `test_manager_env_reaches_unit_and_unit_env_overrides`
- Verified with `cargo test` (21 passed, 0 failed) and `cargo clippy --all-targets -- -D warnings` (clean), plus live D-Bus checks on a private session bus (`GetUnit` on unknown vs known units, `SetEnvironment`/`UnsetAndSetEnvironment`, `ResetFailed`, and `Properties.Get` on `Version`/`Features`).
```

---

## PR-2: `transient-scopes-list-kill`

- **Base:** stacked on `PR-1` (`0001..0003`)
- **Patches:**
  - `0005-systemd1-track-transient-scopes-listunits-killunit.patch` (`APPLIES=yes`)
- **Apply status on `main` + PR-1:** `APPLIES=yes` (no conflicts)
- **`cargo test` on `main` + PR-1..PR-2:** PASS — 23 passed, 0 failed (`manager_test`: 9, `supervisor_test`: 4, `unit_test`: 10)

### Title

`feat(dbus): track transient scopes and add ListUnits and KillUnit`

### Body

```markdown
## What
- Track `.scope` units created via `StartTransientUnit` in `Manager`:
  - `GetUnit` recognizes tracked scopes and exports `UnitInterface` with `ActiveState=active` and `SubState=running` (via a new `with_transient` builder flag).
  - `StopUnit` and `KillUnit` remove tracked scopes so subsequent `GetUnit` calls return `NoSuchUnit`.
- Add `Manager.ListUnits()` returning the standard `a(ssssssouso)` rows for active supervised services and tracked transient scopes.
- Add `Manager.KillUnit(s name, s whom, i signal)` to remove a tracked transient scope or send `signal` to a supervised service's main PID.

## Why
Session managers such as `gnome-session` register launched desktop applications as transient `.scope` units (`app-gnome-*.scope`) via `StartTransientUnit` and later inspect or tear them down with `GetUnit`, `ListUnits`, `StopUnit`, or `KillUnit`. Tracking transient scopes in memory ensures consistent `GetUnit`/`ListUnits` visibility and cleanup even without cgroup creation.

## Testing
- Added tests in `tests/manager_test.rs`:
  - `test_transient_scope_is_tracked_and_removed`
  - `test_transient_unit_interface_reports_active`
- Verified with `cargo test` (23 passed, 0 failed) and `cargo clippy --all-targets -- -D warnings` (clean), plus live D-Bus checks on a private session bus confirming `StartTransientUnit` -> `GetUnit` (`ActiveState=active`) -> `ListUnits` -> `StopUnit`/`KillUnit` -> `GetUnit` (`NoSuchUnit`) and removal from `ListUnits`.
```

---

## PR-3: `target-activation-search-path`

- **Base:** stacked on `PR-1` + `PR-2` (`0001..0003`, `0005`)
- **Patches:**
  - `0004-startunit-requested-target-without-unit-file-fails.patch` (`APPLIES=yes`; also `APPLIES=yes` standalone on `main`)
  - `0006-startunit-start-target-wants-requires-track-targets.patch` (`APPLIES=yes`)
- **Apply status on `main` + PR-1..PR-2:** `APPLIES=yes` (both apply cleanly with no conflicts; `0006` refactors `StartUnit`'s loop—including `0004`'s missing-target error—into `Manager::activate`)
- **`cargo test` on `main` + PR-1..PR-3:** PASS — 29 passed, 0 failed (`manager_test`: 12, `supervisor_test`: 4, `unit_test`: 13)

### Title

`feat(unit,dbus): activate target Wants/Requires, track reached targets, and support full user unit search path`

### Body

```markdown
## What
- Return `org.freedesktop.DBus.Error.FileNotFound` when `StartUnit` is called directly for a `.target` that has no unit file in the search path (while still tolerating missing virtual `.target` dependencies referenced inside an activation plan).
- Extract activation planning/execution into `Manager::activate`:
  - Start services pulled in by a target's `Wants=` and `Requires=` dependencies in topological order.
  - Refuse unsupported `Type=` values (`ServiceType::Unknown`); fail the activation if a `Requires=` dependency of the requested unit is missing or fails to start, while tolerating failing/missing `Wants=` dependencies.
- Track reached targets in `Manager`:
  - `Unit.ActiveState` / `SubState` for targets report `active`/`active` only after `StartUnit` and return to `inactive`/`dead` after `StopUnit` (previously every `.target` always reported `active`).
  - `ListUnits` includes active targets with sub-state `active`.
- Extend `UnitRegistry` unit discovery:
  - Follow the full systemd user search path (`XDG_CONFIG_HOME`, `/etc/systemd/user`, `XDG_RUNTIME_DIR`, `XDG_DATA_HOME`, `XDG_DATA_DIRS`, `/usr/local/lib/systemd/user`, `/usr/lib/systemd/user`, deduplicated).
  - Support `SYSTEMD_UNIT_PATH` (replacing defaults, or splicing defaults in at an empty `:` component like systemd) and add `UnitRegistry::with_search_paths`.
  - Merge unit dependencies from `<unit>.wants/` and `<unit>.requires/` drop-in directories across all search paths.

## Why
- Reporting success when starting a non-existent `.target` causes session managers (e.g. `gnome-session`) to assume systemd owns the session and block indefinitely waiting for a session leader instead of falling back to direct startup.
- Units enabled via `systemctl --user enable` are wired through `.wants/`/`.requires/` directories and frequently live under `$XDG_DATA_HOME/systemd/user` or `$XDG_DATA_DIRS`, which the previous search path did not scan.
- Tracking reached targets fixes false-positive `ActiveState=active` queries before a target has been started.

## Testing
- Added tests in `tests/unit_test.rs` and `tests/manager_test.rs`:
  - `test_registry_loads_target_and_wanted_service_from_dir`
  - `test_registry_merges_wants_directory`
  - `test_parse_unit_path_replaces_or_extends_defaults`
  - `test_start_target_starts_wanted_services`
  - `test_start_target_fails_on_required_service_failure`
  - `test_target_unit_interface_follows_active_set`
- Verified with `cargo test` (29 passed, 0 failed) and `cargo clippy --all-targets -- -D warnings` (clean), plus live private-bus checks for missing-target `FileNotFound` and target `Wants=` activation/stop lifecycle.
```

---

## PR-4: `job-signals-oneshot-remain`

- **Base:** stacked on `PR-1..PR-3` (`0001..0006`)
- **Patches:**
  - `0007-systemd1-job-signals-oneshot-wait-remain-after-exit.patch` (`APPLIES=yes`)
- **Apply status on `main` + PR-1..PR-3:** `APPLIES=yes` (no conflicts)
- **`cargo test` on `main` + PR-1..PR-4 (full series):** PASS — 35 passed, 0 failed (`manager_test`: 14, `supervisor_test`: 7, `unit_test`: 14)

### Title

`feat(dbus,supervisor,unit): emit JobNew/JobRemoved for all jobs, await Type=oneshot, and support RemainAfterExit`

### Body

```markdown
## What
- Add `org.freedesktop.systemd1.Manager.JobNew(u id, o job, s unit)` and emit `JobNew` followed by `JobRemoved(u id, o job, s unit, s result)` for every `StartUnit`, `StopUnit`, and `StartTransientUnit` call (`RestartUnit` delegates to `StartUnit`).
  - When an existing unit fails to activate, `StartUnit` returns the job object path and emits `JobRemoved(..., "failed")` rather than dropping the job silently.
  - Missing root units continue to return `FileNotFound` without creating a job.
- Offload blocking activation and stop work from `zbus`'s executor onto a worker thread (bridged with a oneshot channel so it does not assume a Tokio runtime inside `zbus`'s default executor), preventing D-Bus I/O stalls while waiting on process exit.
- Await `Type=oneshot` `ExecStart` to completion before completing the job (exit 0 -> `"done"`, non-zero -> `"failed"`).
- Parse `[Service] RemainAfterExit=` (systemd boolean values: `yes`/`true`/`1`/`y`/`t`/`on`):
  - Track cleanly exited `RemainAfterExit=yes` services in `Supervisor` (`is_exited`, `is_active`, `exited_units`).
  - Report `ActiveState=active` and `SubState=exited` on `org.freedesktop.systemd1.Unit` and include them in `ListUnits`.
  - Keep `StartUnit` idempotent while active/exited, and clear the state on `StopUnit` (running `ExecStop=` if configured).
  - Without `RemainAfterExit=yes`, a completed `Type=oneshot` unit reports `ActiveState=inactive` / `SubState=dead`.

## Why
Callers that track job lifecycle signals (such as `systemctl --user start --wait` and desktop session managers) wait on `JobNew` / `JobRemoved` to observe completion or failure. Previously, `JobNew` was not emitted, activation failures never emitted `JobRemoved("failed")`, and `Type=oneshot` units returned immediately without awaiting exit status or honoring `RemainAfterExit=`.

## Testing
- Added unit, supervisor, and private `dbus-daemon` integration tests across `tests/unit_test.rs`, `tests/supervisor_test.rs`, and `tests/manager_test.rs`:
  - `test_parse_remain_after_exit`
  - `test_oneshot_waits_for_completion_and_inactive_by_default`
  - `test_oneshot_remain_after_exit_stays_active_until_stopped`
  - `test_oneshot_nonzero_exit_fails`
  - `test_oneshot_unit_interface_remain_after_exit_states`
  - `test_dbus_job_signals_order_and_oneshot_lifecycle`
- Verified with `cargo test` (35 passed, 0 failed) and `cargo clippy --all-targets -- -D warnings` (clean).
```
