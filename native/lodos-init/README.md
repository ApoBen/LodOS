# lodos-init

Minimal PID-1-ish supervisor and `systemctl` shim for the LodOS proot guest (D3).
Rust crate, lib `lodos_init` + bins `lodos-init` and `systemctl`; only dependency: `libc`.

## What
- `lodos-init` (src/bin/lodos_init.rs): boots a set of systemd-style unit files
  (src/unit.rs parses `[Service]`/`[Install]`/`[EnvFile]` sections; service types
  simple/forking/oneshot/dbus/notify), resolves start/stop order from unit
  dependencies (src/graph.rs), supervises them with restart policies and backoff
  (src/supervisor.rs), reaps children as subreaper, handles SIGTERM/SIGCHLD for
  clean shutdown, and logs to a file or stderr (src/log.rs).
- Talks to a Unix socket (default `/run/lodos-init.sock`, src/protocol.rs):
  Start/Stop/Restart/Status requests from clients.
- `systemctl` (src/bin/systemctl.rs): small shim that sends those socket requests;
  supports start/stop/restart/status/enable/disable, `--now`, `-a`, plus
  compatibility flags (`--system`, `--no-pager`, ...) so Debian maintainer scripts
  accept it.
- CLI/env config for the supervisor: `--root`, `--socket`, `--log`, `--target`
  (default `multi-user.target`), `--no-bootstrap`, `--backoff-base-ms`,
  `--backoff-max-ms`, `--stop-timeout-ms`, `--stderr`; env `LODOS_INIT_ROOT`,
  `LODOS_INIT_SOCKET`, `LODOS_INIT_LOG`.

## Why
The LodOS guests (proot Debian rootfs on PC and Android) have no systemd and no
root; something must start the desktop session (dbus, elogind, session bus, phoc,
phosh) in dependency order, restart crashed pieces, and shut everything down
cleanly with no orphans. A single static musl binary keeps this small and portable.

## Build
- From the crate dir: `cargo build --release` (or `cargo check`).
- Static guest binaries (musl x86_64/aarch64) into `build/init/<arch>/`:
  `scripts/build-init.sh <x86_64|aarch64>`.
- Release profile: `strip = true`, `lto = true`, `opt-level = "s"`.

## Test
- `cargo test --locked` (run by scripts/ci-native.sh).
- tests/integration.rs: spawns the real supervisor against temp unit trees —
  search-dir precedence, simple/oneshot lifecycles, exit codes, env-file/
  ExecStartPre handling, crash restart with backoff, clean shutdown.
- tests/static_guest.rs: static-guest checks.

## Used by
- scripts/pc-guest-init.sh: installs `/sbin/lodos-init` (+ shim) into the PC guest rootfs.
- scripts/pc-desktop.sh: boots the guest with `--target=lodos-phosh.target`, then SIGTERMs lodos-init and verifies all guest procs exited.
- scripts/phone-gpu-safety.sh: installs `build/init/aarch64/lodos-init` on the Android side and checks the compositor restarts.
- The `systemctl` bin exists for guests/scripts that call `systemctl`; note the currently installed guest shim is the separate python docker-systemctl-replacement (scripts/install-systemctl-shim.sh, android SystemctlShim.kt).