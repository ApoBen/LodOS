# systemd in proot: spike (T276)

Scope: rootless proot guest (same proot as phone), throwaway rootfs `build/spike-rootfs-t276`. Host `/proc` was NOT bound (incident rule R78). Raw output: `docs/research/systemd-proot.log`.

## Reuse scan

| Candidate | License | Last activity | Fit |
|---|---|---|---|
| docker-systemctl-replacement (systemctl3.py) https://github.com/gdraheim/docker-systemctl-replacement | EUPL-1.2 | pushed 2026-08-02, not archived | Single python script; `systemctl` without PID1, parses `/etc/systemd/system` units. Tested: runs, parses units, but `start` of Type=simple fails without /proc. |
| systemd-shim (Ubuntu/Debian package, orphaned) https://launchpad.net/ubuntu/+source/systemd-shim/8-4 | GPL | last upload old (trusty..xenial era) | Emulates a few `org.freedesktop.systemd1` interfaces ad hoc over D-Bus. Old, no GNOME 49 support, does not cover session manager. Not tested. |
| turnstile (Chimera Linux) https://github.com/chimera-linux/turnstile | BSD-2-Clause | pushed 2025-12-15 | Manages per-user session bus and user services with dinit; not a systemd API, no GNOME session support documented. Not tested. |
| systemd itself https://github.com/systemd/systemd | GPL-2.0 | pushed 2026-12-01 | Real `systemd --user`; needs /proc and cgroup delegation. Tested: fails. |
| runrootless (PRoot-based rootless container) https://github.com/AkihiroSuda/runrootless | Apache-2.0 | - | Proves proot-based container approach; known issues are ptrace/YAMA, not systemd. Not a systemd solution. |
| systemd cgroup-in-userns issue https://github.com/containers/podman/issues/21008 | - | - | Confirms systemd in unprivileged userns needs delegated cgroup2 (Delegate=yes); same blocker as proot. |
| In-repo `systemctl.lodos` (build/init, native/lodos-init) | project | current | Already ships `systemctl` subset (start, stop, restart, status, is-active, enable, disable, list-units, daemon-reload) over lodos-init. Tested: `--help` works. Not a user manager. |

No candidate covers the GNOME 49+ session-manager role. Gentoo has a gnome-session 49.2 patch making systemd optional (see GNOME section), which is build-time, not a runtime substitute.

## Attempts

- A1 `systemd --user` standalone in guest: rc=1, no output at all, even with `--log-level=debug --log-target=console`. Guest has no `/proc` (empty dir; `/proc/self/mountinfo` missing) and no `/sys/fs/cgroup`. systemd cannot start without them. Binding host `/proc` or cgroup would be needed, which the incident rules forbid.
- A2 `systemctl --user`: not run (user manager never started).
- A3 in-repo `systemctl.lodos --help`: works, subset of verbs only.
- A4 docker-systemctl-replacement `systemctl3.py` (upstream master): `--help` and `--version` work. `daemon-reload` parses units with 33 problems (initrd units, getty `WantedBy=getty.target` unknown, `notify-reload` service type unknown, missing `/proc/sys/fs/mqueue`). Test unit `t276-spike.service` (`/bin/sleep 600`): `is-active` inactive, `start` rc=3 "simple start not active" (it cannot find the main PID without /proc), `status` reports loaded/inactive, `stop` rc=0. No leftover guest processes were found afterwards.
- A5 no sudo/root used; all guest commands ran with `env -i` (no DBUS_SESSION_BUS_ADDRESS), `-b /dev` only.

Conclusion from attempts: the shim parses unit files and can report/stop, but starting real services needs `/proc`, and a real user manager needs `/proc` plus cgroups. Both are unavailable in rootless proot without the host-proc binding we ruled out.

## GNOME 49+ requirements

Source: Gentoo gnome-session 49.2 "make systemd optional" patch (diff of meson build), Adrian Vovk's GNOME blog (2025-06-10) and LWN coverage.

Concrete systemd units/targets gnome-session uses (from the patch, meson install set, all user-unit dir):
- `gnome-session@gnome.target.d` drop-in, `gnome-session.target`, `gnome-session@.target`, `gnome-session-wayland.target`, `gnome-session-wayland@.target`, `gnome-session-basic-services.target`, `gnome-session-pre.target`, `gnome-session-manager.target`, `gnome-session-initialized.target`, `gnome-session-shutdown.target`, `gnome-session-x11-services.target`, `gnome-session-x11-services-ready.target`, `gnome-session-x11.target` (x11 only).
- `app-gnome-.scope.d` and `app-flatpak-.scope.d` scope drop-ins (app launch via transient scopes).
- `leader-systemd.c`: session-leader implementation that talks to systemd (removed in the optional build).

Concrete D-Bus/systemd calls (to confirm from upstream 49.x source): `org.freedesktop.systemd1` Manager `StartUnit`/`StopUnit` for the target units above, `StartTransientUnit` for app scopes, `org.freedesktop.systemd1` `Subscribe` to unit state changes, plus `sd_notify` READY/STATUS from gnome-session-binary. Vovk's blog says GNOME 49 needs replacements for both the session leader and the service manager.

Patch is build-time: it removes the systemd dependency but leaves no runtime session manager; the upstream stance is "unsupported".

## Options

1. **Emulate the session manager in lodos-init (ranked first for GNOME 49+).** Effort: medium-high. Implement the target graph above (start order via `resolve_start_order`/`topo_sort_subset`, already present) plus the `StartUnit`/`StartTransientUnit`/`Subscribe` D-Bus subset and sd_notify. Breaks: anything that calls other systemd1 methods; transient scopes need cgroup (can be no-op in proot). Reuses existing `systemctl.lodos` verbs.
2. **Reuse shim (docker-systemctl-replacement) for packaged units only.** Effort: low. Works for `systemctl` status/stop/enable and unit parsing. Breaks: start of services needs /proc; no D-Bus systemd1 API; no session manager. Good as a unit-file front end, not a session solution.
3. **Real `systemd --user` in proot.** Effort: high and blocked. Needs /proc and delegated cgroup2; host /proc binding is forbidden (R78). Not viable rootless.
4. **Patch gnome-session 49.2 to run without a service manager (Gentoo-style).** Effort: medium. Build-time only; loses target-based startup. Keep as fallback only.

Hybrid recommended: option 2 for packaged units, option 1 for the GNOME session.

## VERDICT

VERDICT: emulate
Next step: prototype the gnome-session target graph (the 13 targets above) in lodos-init with `StartUnit`/`Subscribe` over D-Bus, using the shim only for unit files. Verify on the throwaway rootfs with the real gnome-session 49 units.
