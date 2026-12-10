# Flatpak on the phone (T462)

Status: flatpak CLI, flathub remote, install and `flatpak update` (commit pin + update to latest) WORK.
Running a Flatpak app (`flatpak run`, ldconfig step) and Bazaar do NOT work yet. See BLOCKER.

## How it works
- Guest: Debian `flatpak` 1.16.6 (`--user`, remote flathub, runtime org.gnome.Platform//51).
- Flatpak calls `$FLATPAK_BWRAP` = `/usr/local/bin/lodos-bwrap` (DroidDeck bwrap client, Python).
- The client sends the bwrap argv/ops and stdio fds over `/run/lodos/bwrap-spawner.sock`
  (`BwrapSpawnerSocketServer`, app process, `<filesDir>/run/bwrap-spawner.sock`).
- The host side materializes the ops in the rootfs and runs the command in a sibling
  `libproot.so -0 -r rootfs -b ...` (app uid). Nested proot inside the guest hangs on fork, so it is host-side.
- Parental controls: flatpak asks org.freedesktop.Accounts on the system bus. Activation needs
  `dbus-daemon-launch-helper` (setuid root) which fails under tawcroot ("The permission of the setuid helper
  is not correct"). Workaround in `scripts/phone-flatpak-test.sh`: a private dbus-daemon at
  `/run/lodos/sysbus-private` as `DBUS_SYSTEM_BUS_ADDRESS` (no activation files, parental controls off).

## tawcroot patches (patches/tawc/)
- 0008 unprivileged chown to own ids is a no-op. Unprivileged guests forwarded chown(own uid/gid) to the
  host and got EPERM (GnuPG fchown during `flatpak remote-add`).
- 0009 open_tree() returns ENOSYS in the tracer. libglnx `chase_open_tree` used
  open_tree(AT_SYMLINK_NOFOLLOW), which was not trapped, so the kernel opened the raw token symlink and
  statx gave S_IFLNK -> ELOOP. ENOSYS makes libglnx fall back to openat(O_PATH|O_NOFOLLOW), which is emulated.

## Limits
- No sandbox isolation: the shim binds whatever flatpak asks for, apps run with the user's full rights.
  No namespaces, no seccomp, no read-only enforcement.
- Disk usage (guest `du -sh ~/.local/share/flatpak`, after runtime + Calculator + Bazaar install): 2.5G total
  (repo 25M+, runtime + app are the bulk). Runtime tree: ~28k files.
- GPU inside flatpak: NOT MEASURED (no app process ever started, so no GL renderer log).
- Parental-controls / system-bus requirement: flatpak needs a reachable system bus; with none it fails with
  "Could not connect". The private-bus workaround disables real system services for flatpak.

## BLOCKER: runtime files are tawcroot hardlink tokens
- ostree/flatpak hardlink the deploy (`files/`). tawcroot emulates link() by writing `tawcroot:link:<n>`
  symlinks, so on the host `files/bin/env` is a symlink to a token that only tawcroot resolves.
- Sibling proot (spawner) cannot resolve them: `proot error: '/usr/bin/env' not found`, then
  `error: ldconfig failed, exit status 256`. Any `flatpak run` fails here (also Bazaar).
- Tried: spawner runner = tawcroot instead of proot. The bind of the runtime dir then exits 60
  silently (tawcroot `-b` bypasses token resolution). Reverted.
- Real fix options: (a) tawcroot resolves tokens for bind sources; (b) tawcroot link() copies instead of
  tokens for ostree deploys; (c) ostree copy-checkout mode in flatpak.

## Run times
- Desktop boot until bwrap-spawner.sock exists: under 60 s (boot check, observed).
- Full script run: not timed (gradle build + boot + guest steps).

## Spawner now runs the sandbox under tawcroot (T462 a2)

- Root cause of `proot error: '/usr/bin/env' not found`: the flatpak runtime/app deploy holds ostree hardlinks, which tawcroot emulates as token symlinks (`tawcroot:link:N`, resolved via the link store). The sibling proot cannot follow them. tawcroot itself skipped its resolver for bind-routed paths, so a runtime bound as `/usr` failed too (loader exit 60 = cannot open the binary).
- Fix: tawcroot patch 0010 (token resolution inside `:ro` binds; bind caps 48, exec ferry used to drop binds beyond 16) and the spawner (`BwrapSpawnerSocketServer.kt`) uses `GuestRunner.TAWCROOT`; `/usr` and `/app` binds are passed as `:ro`.
- Spawner adaptations: the sandbox shares the guest rootfs, so ops targeting `/etc`, `/.flatpak-info`, `/run/host` are skipped (they used to overwrite the guest passwd, hosts, resolv.conf, ld.so.conf); store-object binds are skipped; socket binds (wayland, dbus proxy) become symlinks to their `/run/lodos` path; `LD_LIBRARY_PATH` is derived from flatpak's ld.so.conf (cached as `<checksum>.dirs` next to the generated cache) because `/etc/ld.so.cache` is not replaced; `WAYLAND_DISPLAY=/run/flatpak/wayland-0`; `/run/lodos` mount point chmod 700 (mode 000 broke the symlink walk).
- Limits: still no isolation (shared rootfs and home); no per-app /etc, no /.flatpak-info; GPU not measured (software path assumed); the Calculator GUI step in the test did not stay alive (only Bazaar is verified running); screenshot shows the LodOS app grid with the Flatpak Calculator icon, not a Bazaar window.

### Wayland fix (T462 a2, review)

- Probe: inside the sandbox `XDG_RUNTIME_DIR=/run/user/1000`, `WAYLAND_DISPLAY=/run/flatpak/wayland-0` -> symlink to flatpak's wayland-security-context socket `/run/lodos/.flatpak/wl/wayland-XXXX`. connect() succeeds (also as uid 1000; the `chmod 700 rootfs/run/lodos` was needed for the symlink walk) but the compositor never answers on that socket (WAYLAND_DEBUG shows get_registry/sync without replies), so GTK reports `Failed to open display`. The earlier BAZAAR_RUN_OK=1 was a false positive (only the flatpak/daemon process was alive).
- Fix: the spawner points `/run/flatpak/wayland-0` at the session's real socket `/run/lodos/wayland-0` (`socketLinkTarget`). Bazaar and Calculator now open windows. Test script checks: app process alive after 15-20 s, no `Failed to open display`, and (Bazaar, WAYLAND_DEBUG=1) a `get_toplevel` request.
- Screenshot `docs/screens/T462-bazaar.png` shows the Bazaar window (Explore page, "cached version of Flathub" banner: remote summary fetch hit an SSL cert error, so the store list is empty). GPU renderer not visible; software rendering assumed. Guest /etc files verified unchanged by the final spawner (md5 and mtimes).
