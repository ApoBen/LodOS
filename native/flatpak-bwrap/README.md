# flatpak-bwrap

## What

A bwrap-compatible shim plus a PC host server that let Flatpak start its apps on a
host where bwrap user namespaces are unavailable. Everything here is Python 3, stdlib only.

- `droiddeck-bwrap` (543 lines): vendored bwrap shim from Droid-Deck/DroidDeck at
  commit `8cf1e60cc2672782c2f85f9bc6bbf0e7d4d89946`, GPL-3.0. It parses bwrap
  options (`--bind`, `--ro-bind`, `--file`, `--symlink`, `--dir`, `--setenv`,
  `--chdir`, ...). If the request remaps nothing it execs in place; otherwise it
  forwards argv, environment, operations and stdin/stdout/stderr to the spawner
  over a path Unix socket (from `/etc/lodos/bwrap-spawner.sock` when
  `DROIDDECK_BWRAP_SOCKET` is unset), and returns the exit status it receives.
  x86 programs are run through FEX from `/usr/local/bin` when it is installed.
- `lodos-bwrap-spawner.py` (169 lines): host-side server,
  `usage: lodos-bwrap-spawner.py SOCKET ROOTFS PROOT`. It accepts that request,
  materializes dir/symlink/file operations inside ROOTFS (paths checked so they
  cannot escape it), and runs the command in a sibling `proot -0 -r ROOTFS` with
  the binds translated to `-b` flags.
- `test_lodos_bwrap_spawner.py` (113 lines): stdlib `unittest` tests (10 cases)
  for the spawner's path resolution, operation materialization and socket reading.

LodOS modifications to the shim are kept as patches in `patches/droiddeck/`.

## Why

On the target hardware bwrap cannot create user namespaces and a nested proot
inside the guest hangs when commands fork. So the guest keeps the shim as a thin
forwarding client and the actual process starts on the host in a sibling proot
against the same rootfs. See `docs/research/flatpak-proot.md` for the measurements
and the two patches' rationale.

Known limit: the PoC handles bind, dir, symlink and file operations and skips the
requested dev/proc options; read-only binds are not enforced.

## Build

No build step: the shim and the spawner are run in place by `python3`, and the
test needs only the Python standard library. The integration tests expect a guest
rootfs from `scripts/pc-guest.sh setup` and a host `proot` from
`scripts/build-proot-pc.sh`.

## Test

Unit tests:

```
python3 -I native/flatpak-bwrap/test_lodos_bwrap_spawner.py
```

Integration tests (need the PC guest rootfs and proot built first):

- `scripts/flatpak-spawner-selftest.sh` — sends a bwrap request from inside the
  guest to the sibling proot, checks stdout and exit-code passthrough, then times
  20 sequential spawns.
- `scripts/flatpak-run-test.sh` — installs `org.freedesktop.Platform//24.08` and
  runs `flatpak --user run ... sh -c ...` through the shim.

## Used by

- `scripts/flatpak-spawner-selftest.sh` and `scripts/flatpak-run-test.sh` copy
  `droiddeck-bwrap` into the guest rootfs and start `lodos-bwrap-spawner.py`.
- `orch/accept/T403.sh` checks the vendored shim and spawner exist.
- `orch/accept/T533.sh` runs `test_lodos_bwrap_spawner.py` and requires at least
  three tests.
- No code in `android/app` references these files.
