# org.freedesktop.systemd1 D-Bus subset shim (T296)

Pure PC research. No guest run. Sources checked via `gh api` on 2026-12-02.
Caveat: sources read are GNOME `main` / flatpak `main` / xdp `main`, not the GNOME 48/49 tags. Verify call sites against the exact tag before coding.

## 1. Reuse scan

| Repo | Lang / license | Last push | What it does | Fit |
|---|---|---|---|---|
| https://github.com/glaulher/systemd-user-shim | Rust / GPL-3.0 | 2026-11-21 | Session-bus daemon claiming `org.freedesktop.systemd1`; `Manager.StartUnit/StopUnit/RestartUnit/GetUnit/LoadUnit/Subscribe/Unsubscribe`, signals `JobRemoved`/`UnitNew`, Unit `ActiveState/SubState/LoadState`. Unit parser, Kahn topo sort, supervisor. zbus 6.5, tokio, 15 tests. | **Best fit.** GPL-3 compatible, zbus, same target (non-systemd GNOME). Missing `StartTransientUnit`. Very young (0 stars, 3 commits). |
| https://github.com/grisuno/fakesystemD | Python / AGPL-3.0 | 2026-10-08 | Emulates systemd D-Bus + `sd_notify` socket. | Fallback only. AGPL is not plain GPL-3; Python in guest. Reference, not vendor. |
| https://github.com/NEURAX-FX/systemd1-broker | C / GPL-2.0 | 2026-10-01 | Focused systemd D-Bus broker backed by `servicectl`. | Reference. GPL-2.0-only is not GPL-3-compatible unless "or later"; check before reuse. |
| https://github.com/andsens/systemd1-shim | Go / no license | 2026-11-05 | Mock systemd1 LaunchHelper. | Reject (no license). |
| https://github.com/lucab/zbus_systemd | Rust / no license field | 2026-10-21 | Generated zbus client for systemd (client side only). | Reference for interface types. Not a server. |
| https://github.com/elogind/elogind | C / GPL-2.0 | 2026-11-17 | logind extracted. Provides `org.freedesktop.login1`, not systemd1. | Already in D3 stack. Not a systemd1 replacement. |
| https://github.com/systemd/systemd | C / GPL-2.0 | 2026-12-01 | Real systemd. | Rejected: T276 verdict, `--user` dies on cgroup2 in proot. |
| `gnome-session-ctl` / `uselessd` | - | - | Not found on GitHub (404). | None. |

gh repo search for "gnome-session shim" / "fake systemd dbus" surfaced nothing relevant beyond the above.

## 2. What GNOME / flatpak actually call on systemd1

Checked on `main` of each repo.

- **flatpak** `common/flatpak-run.c` (~L1007-1030): `org.freedesktop.systemd1.Manager.StartTransientUnit` on the *user* bus, name `app-flatpak-<app>-<instance>.scope`, property `PIDs=[getpid()]`. Connects to `/run/user/<uid>/bus` directly. Failure is non-fatal: it logs "Failed to run in transient scope" and runs the app anyway. Interface copy: `data/org.freedesktop.systemd1.xml`.
- **gnome-session** `gnome-session/leader-systemd.c`: `Manager.GetUnit(name)`, then `org.freedesktop.systemd1.Unit` proxy, cached property `ActiveState`, `PropertiesChanged` for changes. Also `Manager.StartUnit`, `Manager.ResetFailed`. Used for the session leader / monitor unit.
- **gnome-session** `gnome-session/gsm-util.c` (~L330-380): `Manager.SetEnvironment` / `UnsetAndSetEnvironment` on systemd1 (sync env into the user manager). Also `gnome_start_systemd_scope` from libgnome-desktop for app scopes.
- **gnome-session** `gnome-session/gsm-systemd.c`: uses `org.freedesktop.login1.Manager` (Inhibit, SetIdleHint, Suspend/PowerOff), not systemd1. Out of scope for this shim; elogind covers it.
- **gnome-session** `tools/gnome-session-ctl.c`: calls `org.freedesktop.systemd1.Manager.StartUnit` / `StopUnit` on `dbus.service` (`--restart-dbus`).
- **gnome-shell** `src/shell-util.c`: `Manager.JobRemoved` signal subscription, waits for a job to finish after a systemd call. Also reads own unit name to detect "systemd managed" (fails gracefully: "Not systemd managed").
- **xdg-desktop-portal** (flatpak/xdg-desktop-portal): no systemd1 calls found in the probed files.

Minimal method/signal set (union of the above):

| Item | Used by | Needed? |
|---|---|---|
| `Manager.StartUnit(s,s)->o` | gnome-session leader, ctl | yes |
| `Manager.StopUnit(s,s)->o` | gnome-session-ctl | yes |
| `Manager.GetUnit(s)->o` (NoSuchUnit error if absent) | leader | yes |
| `Manager.StartTransientUnit(s,s,a(sv),a(sa(sv)))->o` | flatpak (scope), libgnome-desktop | yes, but can return a stub job and create no real process (flatpak tolerates failure) |
| `Manager.ResetFailed()` | leader | yes (no-op ok) |
| `Manager.SetEnvironment(as)` / `UnsetAndSetEnvironment` | gsm-util | yes (store in shim env table, pass to units) |
| `Manager.Subscribe()` / `Unsubscribe()` | shell, leader | yes (no-op ok) |
| signal `Manager.JobRemoved(u,o,s,s)` | shell-util | yes |
| signal `Manager.UnitNew(s,o)` | optional | no |
| `Unit.ActiveState` / `SubState` / `LoadState` props + `PropertiesChanged` | leader | yes |
| `Manager.Get/GetAll` on Manager props | libs that probe `Version`/`Features` | yes, minimal |

Not needed for first cut: `Reload`, `Reexecute`, `StartAuxiliaryUnit`, Job objects, `Unit.Start/Stop` methods, timers/sockets.

## 3. Options

A. **Reuse glaulher/systemd-user-shim** (fork, pin commit, GPL-3.0). Add `StartTransientUnit` (create a scope object, no process; reply job, emit JobRemoved) and `SetEnvironment`. Pros: working zbus server with tests, already speaks the right unit names. Cons: 3 commits old, depends on tokio (heavy for a PID-1-ish init), not yet run on our rootfs.

B. **Build in `native/lodos-init`** (Rust, currently `libc` only). Implement the table above. Pros: one init, no new process, fits D3 "no systemd". Cons: needs zbus or a hand-written D-Bus wire parser (large). Adds deps to a crate that is libc-only today.

C. **Separate crate `native/lodos-systemd1`** (zbus) that talks to lodos-init over its existing Unix socket protocol (`protocol.rs`). Pros: keeps init minimal, allows option A's code. Cons: one more process, one more protocol hop.

## 4. Recommendation

Decision: reuse glaulher/systemd-user-shim as the base (option A, forked and pinned, GPL-3.0); add `StartTransientUnit` and `SetEnvironment` in the fork; keep option B as fallback if the fork fails the guest test.

Why: it already implements 80% of the table with zbus and tests. Writing it from scratch is a week of D-Bus wire work for the same result. Risk is maturity, so pin it and keep the fork under `third_party/` with patches in `patches/systemd-user-shim/`.

Effort (estimate): fork + 2 methods + guest smoke test (gnome-session leader reaches active): ~1-2 days.

Risks:
- Young repo, one author, 0 stars. Pin the commit; audit `process.rs` (it runs ExecStart as the user).
- Process-kill hazard (R78): the shim must never `pkill` by pattern. Its SIGTERM/SIGKILL on unit PIDs must be limited to PIDs it spawned.
- proot has no PID/bus isolation: the shim must bind to its own bus only (`DBUS_SESSION_BUS_ADDRESS` of the guest), never the host `/run/user`.
- Flatpak scopes: returning a fake job is safe. Doing real cgroup work is not (cgroup2 fails in proot, T276).
- GPL: the fork is GPL-3.0-or-later, compatible with LodOS (GPL-3.0-or-later). Record in THIRD_PARTY.md.

## 5. Ordered follow-up tasks

1. **T-A** Clone glaulher/systemd-user-shim into `third_party/src/`, pin commit, `cargo test` on host, record in THIRD_PARTY.md. (PC, no guest.)
2. **T-B** Patch: add `StartTransientUnit` (scope stub, emits JobRemoved) and `SetEnvironment`, with a unit test. Patch file under `patches/systemd-user-shim/0001-*.patch`.
3. **T-C** Guest smoke test in throwaway rootfs (`build/spike-rootfs-<id>`, never the shared pc-rootfs): start shim on session bus, `gdbus call` GetUnit/StartUnit, confirm no host PID touched.
4. **T-D** Wire into guest-setup as an optional unit (after T295 systemctl shim). Keep `systemctl` shim and the D-Bus shim separate.
5. **T-E** Flatpak check: `flatpak run` with the shim present logs no scope error; without it, still runs (non-fatal path).

Fallback if T-C fails: option B (build in lodos-init) or C.

VERDICT: reuse glaulher/systemd-user-shim (fork, GPL-3.0, pinned; fallback build in lodos-init)
