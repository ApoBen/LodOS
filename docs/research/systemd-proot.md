# systemd in proot: spike (T276)

Scope: rootless guest (proot on phone; PC prototype under `scripts/spike-sandbox.sh`,
bwrap private pid/mount/ipc/uts/cgroup namespaces, private `/proc`). Throwaway rootfs
`build/spike-rootfs-t276` (Debian 13, systemd 257.13, with python3 + dbus installed).
Raw output: `docs/research/systemd-proot.log`.

## Reuse scan

| Candidate | URL | License | Last activity | Fit |
|---|---|---|---|---|
| docker-systemctl-replacement (`systemctl3.py`) | https://github.com/gdraheim/docker-systemctl-replacement | EUPL-1.2 (GPLv3-compatible) | pushed 2026-08-02, master 15a2509, not archived | Python `systemctl` without PID1. Parses `/etc/systemd/system` + `--user` units, starts/stops/stats real processes using `/proc`. No D-Bus, no PID1 semantics, no cgroups. Tested: works (below). |
| systemd-shim | https://launchpad.net/ubuntu/+source/systemd-shim | GPL | last upload 9-1bzr4ubuntu1, 2016-03-01 | Implements a subset of `org.freedesktop.systemd1.Manager` on the **system bus**, backed by Upstart. No `GetUnit`, no `SetEnvironment`/`ResetFailed`, no `Unit.ActiveState`, no session bus, no user manager. Dead before GNOME 49 existed. Not usable. |
| turnstile (Chimera Linux) | https://github.com/chimera-linux/turnstile | BSD-2-Clause | pushed 2025-12-15 | Per-user service manager + private session bus on top of dinit. No systemd1 D-Bus API; Chimera's GNOME packaging does not make it a systemd user manager. Not a drop-in. |
| systemd upstream | https://github.com/systemd/systemd | GPL-2.0 / LGPL-2.1 (mixed) | pushed 2026-12-01 | Real `systemd --user`. Requires `/proc` and a writable/delegated cgroup2. Blocked in proot. |
| podman/userns cgroup issue | https://github.com/containers/podman/issues/21008 | - | - | Confirms systemd in an unprivileged userns needs cgroup2 `Delegate=yes`; same blocker as proot. |
| gnome-session 49 (requirements source) | https://gitlab.gnome.org/GNOME/gnome-session | GPL-2.0 | 49.0 tag | Source of the exact systemd1 calls/units below. Its builtin service manager was removed in 49.beta. |
| gnome-desktop `gnome_start_systemd_scope` | https://gitlab.gnome.org/GNOME/gnome-desktop | LGPL-2.0 | master | Issues `StartTransientUnit` for app scopes (app launch), session bus. |
| Gentoo "make systemd optional" patch | https://gitlab.gnome.org/GNOME/gnome-session (downstream patch in gentoo repo) | GPL-2.0 | 49.2 | Build-time only: removes the init-worker and expects the distro to *supply its own leader*. Not a runtime substitute. Patch URL: https://raw.githubusercontent.com/gentoo/gentoo/master/gnome-base/gnome-session/files/gnome-session-49.2-Make-systemd-optional.patch |

Conclusion: only one reusable piece is actually usable for us: `systemctl3.py` for
unit-file management. Nothing reusable implements the systemd user manager / systemd1
API that gnome-session 49 calls. No candidate is a GNOME 49 session manager.

## Attempts

All guest commands ran through `scripts/spike-sandbox.sh build/spike-rootfs-t276`
(private `/proc`, no host `/proc` bind, `env -i`, no host DBUS address). Guest uid 1000
had a `/etc/passwd` entry added in the throwaway rootfs only (systemctl3.py needs getpwuid).

1. **Real `systemd --user` (systemd 257.13)** — rc=1, no console message (no `/dev/console`
   in the sandbox). `strace` shows the exact stop: `statfs("/sys/fs/cgroup/") = -1 ENOENT`
   then `exit_group(1)`. With `/run/systemd/system` created (the `sd_booted()` chroot
   workaround) it gets past "Trying to run as user instance, but the system has not been
   booted with systemd", then still exits on the cgroup check. With `/sys/fs/cgroup`
   created as a plain directory, `statfs` returns `EXT2_SUPER_MAGIC` and it still exits 1.
   `mount -t cgroup2 none /sys/fs/cgroup` → `must be superuser to use mount` (rc=32).
   So in the sandbox the blocker is cgroup2 (absent + cannot mount). On the phone guest
   `/sys/fs/cgroup` exists (Android) but is expected not to be delegated/writable to the app —
   the same blocker documented by rootless podman; not tested on the phone in this task.
   `systemd --user` is not viable without a writable delegated cgroup2.
2. **`systemctl3.py` (docker-systemctl-replacement, master 15a2509) with `/proc` present** —
   `daemon-reload` rc=0 (warnings only: initrd units, `WantedBy=lodos-phosh.target` unknown).
   - packaged system unit: `start dbus.service` (the real lodos `dbus.service` override with
     `ExecStartPre=/usr/local/lib/lodos/sysbus-prep`) → rc=0, `is-active` **active**,
     `status` shows `Active: active (running)`, `stop` rc=0.
   - user unit: `--user start/is-active/stop` of `~/.config/systemd/user/t276-user.service`
     (`/bin/sleep 300`) → rc=0 / **active** / rc=0.
   - invoked through a `systemctl` symlink (PATH drop-in) both scopes also work (log A4b).
   - Earlier proot run without a visible `/proc` made `start` fail (`simple start not active`);
     that was a test-setup artifact. The real guest launches bind `-b /proc -b /sys`
     (scripts/phone-guest-lib.sh, scripts/phone-run.sh, scripts/pc-guest.sh), so the shim's
     `/proc` requirement is met there.
   - API surface: `grep org.freedesktop.systemd1` in systemctl3.py → **0 hits**; the only
     "dbus" is a `Type=dbus` unit type. It never owns a bus name, never answers
     `StartUnit`/`GetUnit`, does not implement `Unit.ActiveState` or PropertiesChanged.
3. **systemd-shim source** (launchpad git, 9d5aea2 2016-03-01) — owns
   `org.freedesktop.systemd1` on `G_BUS_TYPE_SYSTEM` only; methods are
   `StartUnit`/`StopUnit`/`StartTransientUnit`/`Subscribe`/`Reload`/`EnableUnitFiles`/
   `DisableUnitFiles`/`GetUnitFileState`, backed by Upstart. Missing everything gnome-session 49
   uses on the *session* bus (`GetUnit`, `ResetFailed`, `SetEnvironment`,
   `UnsetAndSetEnvironment`, `Unit.ActiveState`). Not testable on Debian 13 (no Upstart).
4. **Emulation prototype** (`/root/t276-api-test.py` in the throwaway rootfs, ~100 lines,
   PyGObject + private `dbus-daemon --session`) — implements the exact 49 subset and passed a
   GDBus client test: `GetUnit` → unit path, unknown unit → `org.freedesktop.systemd1.NoSuchUnit`,
   `ResetFailed`, `UnsetAndSetEnvironment`, `StartUnit` (unit property `ActiveState`
   inactive→active via `PropertiesChanged`), `StopUnit`; client rc=0. No cgroup needed.
   The stub shows the D-Bus part is small; real work is wiring it to lodos-init's supervisor.

## GNOME 49+ requirements

Source: gnome-session 49.0 (git tag). GNOME 49.beta **removed the builtin service manager**;
the session is a set of systemd user units. Exact calls found in the source:

Manager (`org.freedesktop.systemd1`, path `/org/freedesktop/systemd1`,
iface `org.freedesktop.systemd1.Manager`, on the **session bus**):
- `GetUnit(s) → (o)` — leader-systemd.c; unknown unit must return
  `org.freedesktop.systemd1.NoSuchUnit`.
- `StartUnit(s unit, s mode) → (o)` — leader starts
  `gnome-session-${XDG_SESSION_TYPE}@${session}.target` with mode `fail`;
  shutdown uses `gnome-session-shutdown.target` + `replace-irreversibly`;
  `gnome-session-ctl` starts shutdown target too.
- `StopUnit(s, s)` — `gnome-session-ctl --restart-dbus`: `dbus.service`, mode `fail`.
- `ResetFailed()` — leader, before starting the target.
- `SetEnvironment(as)` — gsm-util.c `gsm_util_update_user_environment()`.
- `UnsetAndSetEnvironment(as unset, as set)` — gsm-util.c `gsm_util_export_user_environment()`
  at leader startup (uploads the session environment).
Unit objects: `org.freedesktop.systemd1.Unit` property **`ActiveState`** (read; compared to
`"active"`/`"inactive"`) and `PropertiesChanged` — leader waits for
`graphical-session-pre.target` to go inactive during shutdown, and refuses to start if the
session target is already active.
- App scopes: gnome-desktop `gnome_start_systemd_scope()` calls
  `StartTransientUnit(s name, s "fail", a(sv) props, a(sa(sv)) aux) → (o)` with props
  `Description`, `PIDs` (au of the app pid), `CollectMode=inactive-or-failed`; used by
  gsm-app.c for launched apps. Failure is non-fatal (warning only).
- `sd_notify`: `READY=1`, `STATUS=...`, `STOPPING=1` from the session manager and
  `gnome-session-monitor.service`/`gnome-session-ctl --monitor`; the units are `Type=notify`.
  Needs a per-service `NOTIFY_SOCKET` and waiting for `READY=1` before `After=` dependents.
- Session/unit names used: `gnome-session-${type}@${session}.target` (e.g.
  `gnome-session-wayland@gnome.target`), `gnome-session.target`,
  `gnome-session-{pre,manager,basic-services,initialized,shutdown}.target`,
  `gnome-session-wayland.target`, `gnome-session-wayland@.target`, x11 equivalents,
  `gnome-session-monitor.service`, `gnome-session-manager@.service`,
  `gnome-session-restart-dbus.service`, `gnome-session-signal-init.service`,
  `graphical-session.target`, `graphical-session-pre.target`, `app-gnome-*.scope`,
  `app-flatpak-*.scope`.
- Separate from systemd1: gsm-systemd.c uses the logind API (`org.freedesktop.login1`,
  `sd-login`) for inhibitors/session id. That part is already covered by elogind/libelogind
  in LodOS; it is not the blocker.
- Gentoo's `Make-systemd-optional.patch` only removes unit installation and the
  init-worker; it explicitly requires "you must supply your own leader". Not a runtime fix.

Effort to emulate in lodos-init (existing `graph.rs` target ordering, `unit.rs` parser,
supervisor): 7 Manager methods (incl. `StartTransientUnit`) + one service name +
`Unit.ActiveState` + PropertiesChanged
+ per-unit NOTIFY_SOCKET/READY; map StartUnit(target) onto `resolve_start_order()` and the
supervisor, ResetFailed onto state reset, env setters onto unit env. Transient scopes can be
bookkeeping only (no cgroup), and killing an app scope must use tracked PIDs. Estimate 2-4
days plus tests; desktop-relevant bugs will be in ordering/notify details, not the bus code.

## Options

1. **Hybrid (recommended, matches "reuse shim"): `systemctl3.py` for units + emulated
   systemd1 user manager for the session.** Effort: low for the shim (install one script,
   use real unit files; measured working), medium for the emulation (2-4 days, above).
   Breaks: shim has no D-Bus/cgroups/socket activation and its start tracking is `/proc`-based;
   emulation has no real cgroups (resource control, scope kill by cgroup) and only the 49
   subset of systemd1, so other systemd-only daemons that call a different method fail.
   The shim alone cannot satisfy gnome-session 49.
2. **Emulate only (lodos-init native).** Same emulation work; drops the shim and its Python
   dependency, but reimplements unit start/stop/dependency handling that `systemctl3.py`
   already does. Only worth it if the Python script's behaviour diverges from what we need.
3. **Real `systemd --user`.** Blocked: needs writable cgroup2 delegation; proot cannot mount
   it and the Android hierarchy is expected not to be delegated. Host `/proc`/cgroup binds do
   not grant write access. Not viable rootless; re-check only if the phone gains a delegated
   cgroup (e.g. via a root helper, which is out of scope/no sudo).
4. **systemd-shim (Ubuntu) / turnstile / Gentoo build patch.** Not viable as session manager:
   system bus only + Upstart (dead), no systemd1 API, or build-time removal with no leader.
5. **Keep GNOME 48 / phosh 0.46 (current trixie) and skip this.** Zero effort, loses laptop
   parity (49+ apps and units assume a user manager). Fallback only.

## VERDICT

VERDICT: shim
Next step: adopt `docker-systemctl-replacement` as the guest `systemctl` for packaged
system/user units (works with the `/proc` already bound on phone/tablet), and implement the
small `org.freedesktop.systemd1` user-manager subset in lodos-init for gnome-session 49
(the prototype in `docs/research/systemd-proot.log` covers all calls). Do not attempt real
`systemd --user` in proot; cgroup2 is the hard blocker.
