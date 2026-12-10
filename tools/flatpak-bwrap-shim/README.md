# Flatpak bwrap shim (T274)

## What

Small bash shim (`bwrap`) that translates the bwrap subset flatpak uses into proot binds (-b), physical symlinks/dirs, env and cwd. No isolation: no namespaces, no seccomp, no read-only enforcement. Purpose: enable `flatpak --user` to install and run apps inside a proot guest when bwrap cannot use user namespaces (e.g., phone: none). Part of T274 spike.

## Why

Flatpak depends on bwrap for sandbox isolation. Phone has no user namespaces, so real bwrap cannot create a proper sandbox. Existing bwrap shim (DroidDeck's `droiddeck-bwrap`) is coupled to their launcher and socket spawner. Need a lightweight shim to translate bwrap args to proot binds for research/testing. Nested proot hangs on fork, so this shim works sandbox-only (not nested proot). Future upgrade: host-side spawner to avoid nested fork hang (T403, T406).

## Build

No build needed: bash script at `tools/flatpak-bwrap-shim/bwrap`. Prerequisite: `proot-t274` (or `LODOS_PROOT` env var) in guest PATH. Executable via `FLATPAK_BWRAP=/path/to/bwrap ...`.

## Test

Run `tools/flatpak-bwrap-shim/selftest.sh <rootfs>` to test the shim with bwrap-style argv via --args fd. Selftest installs the shim at `/usr/local/bin/bwrap-shim` in the guest rootfs and verifies it sees argv items NUL-separated, --dir, --symlink, --setenv, --chdir, --ro-bind-data. Returns `SHIM_SELFTEST=ok` if all assertions pass.

## Used by

Currently used only for research (T274 spike, docs/research/flatpak-proot.md). Future: could be used by T462 (Flatpak + Bazaar store), T403 (spawner), T406 (real run). Not used in scripts/, android/, native/, tools/, guest/, patches/ orch/ (accept script only). Called from: orch/accept/T587.sh (accept check), orch/tasks/T274.md, orch/tasks/T462.md, docs/research/flatpak-proot.md.
