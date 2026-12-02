# systemd1 shim phone smoke test (T306)

Target: static musl aarch64 binary `build/systemd-user-shim-aarch64` (`6,864,952` bytes, `ELF 64-bit LSB executable, ARM aarch64, statically linked`, sha256 `79f8799c3d6468dd453ab4406d3b5d1e56681c53b0f3d5d8b664646b2a77aa89`), built via `scripts/build-systemd-shim.sh` with patches `0001`–`0005` applied.

Environment:
- Device: POCO X7 Pro (`2412DPC0AG`, Android SDK 36, `Linux 6.6.118-android15-8-ge56cf6b09cca-ab15511674-4k aarch64`), ADB shell uid (`$ANDROID_SERIAL` from `orch/local/env`), staged under `/data/local/tmp/lodos/systemd-shim/`.
- Guest: Debian 13.7 arm64 under proot (`scripts/phone-run.sh`, default proot seccomp enabled, `--kill-on-exit`), `dbus-daemon 1.16.2`, `gdbus`, `busctl` (255).
- Bus isolation: private `dbus-run-session --config-file` listening on a per-run abstract socket (`unix:abstract=/tmp/lodos-shim-smoke-<pid>`) with an isolated `<servicedir>` containing `org.freedesktop.systemd1.service` (`Exec=/tmp/lodos-shim-bin/systemd-user-shim`, no arguments, matching `SystemdUserShim.kt`). No host/app bus touched; cleanup stops only saved PIDs (no pattern kills, R78).

Script: `scripts/phone-systemd-shim-smoke.sh` (accepted by `orch/accept/T306.sh`).

## Result: `SHIM_SMOKE=PASS` (all 32 checks passed, ~7s, 0 leftover processes)

| Check | Tool | Reply / behaviour | Result |
|---|---|---|---|
| D-Bus activation (`Properties.Get Version`) | `gdbus` | `dbus-daemon` activated `org.freedesktop.systemd1` in ~16 ms; returned `(<'0.1.0'>,)` | PASS |
| `NameHasOwner` + `GetConnectionUnixProcessID` | `gdbus` | `true`, live shim PID resolved | PASS |
| `GetUnit('nope.service')` | `gdbus` | `org.freedesktop.systemd1.Error.NoSuchUnit` (patch 0002) | PASS |
| `GetUnit('lodos-smoke.service')` (stopped) | `gdbus` | `/org/freedesktop/systemd1/unit/...` | PASS |
| `StartUnit('nope.service', 'replace')` | `gdbus` | `FileNotFound` | PASS |
| `StartUnit('nope.target', 'fail')` | `gdbus` | `FileNotFound` (patch 0004) | PASS |
| `StartUnit('lodos-smoke.service', 'replace')` | `gdbus` | `/org/freedesktop/systemd1/job/...`; spawned `/bin/sleep 300` as child of shim | PASS |
| `GetUnit('lodos-smoke.service')` + `ActiveState` | `gdbus` | unit object path + `active` | PASS |
| `StartTransientUnit('lodos-smoke-tr.scope', ...)` | `gdbus` | `/org/freedesktop/systemd1/job/...` (patch 0001) | PASS |
| Transient scope `GetUnit` / `ActiveState` / `ListUnits` | `gdbus` | object path, `active`, listed (patch 0005) | PASS |
| `KillUnit('lodos-kill-tr.scope', 'all', 15)` | `gdbus` | `()`, subsequent `GetUnit` -> `NoSuchUnit` (patch 0005) | PASS |
| `StopUnit('lodos-smoke-tr.scope', 'replace')` | `gdbus` | job path, subsequent `GetUnit` -> `NoSuchUnit` (patch 0005) | PASS |
| `SetEnvironment(['LODOS_T306=1'])` | `gdbus` | `()` (patch 0001) | PASS |
| `ResetFailed()` | `gdbus` | `()` (patch 0003) | PASS |
| `UnsetAndSetEnvironment` + `Features` + `GetAll` | `gdbus` | `()`, string, contains `'Version'` (patch 0003) | PASS |
| Env propagation (`lodos-env.service`) | `gdbus` | spawned unit observed `LODOS_T306_ENV=ok` | PASS |
| `GetUnit` (running / unknown) | `busctl --user` | object path / `Call failed: Unit nope-busctl.service not loaded.` | PASS |
| `StartTransientUnit` + `StopUnit` | `busctl --user` | job path + clean removal | PASS |
| `StopUnit('lodos-smoke.service', 'replace')` | `gdbus` | SIGTERM sent, child exited gracefully and reaped | PASS |
| Shim liveness + teardown | shell | shim alive through all calls; stopped cleanly by saved PID; `ps` clean | PASS |

## Device findings

1. **Static musl binary runs cleanly under proot with seccomp enabled**: no `PROOT_NO_SECCOMP=1`, no bionic/glibc mismatch, no shim or app fixes required.
2. **D-Bus activation without arguments works live**: `Exec=/path/to/systemd-user-shim` (the exact format installed by `SystemdUserShim.kt`) activates on demand on `DBUS_SESSION_BUS_ADDRESS` and claims `org.freedesktop.systemd1` in ~16 ms.
3. **Abstract session bus sockets work in `zbus`**: at ADB shell uid, Android SELinux restricts path `AF_UNIX` binds (R13), so the smoke test uses `unix:abstract=/tmp/lodos-shim-smoke-<pid>`. `zbus::connection::Builder::session()` parses and connects to the abstract socket without issues. (At app uid, path sockets under `<filesDir>/run` are also permitted per D15/R13.)
4. **Minor benign warning**: `dbus-daemon` logs `Failed to set fd limit to 65536: Operation not permitted` in rootless proot (expected, non-fatal).
5. **Client formatting note**: `gdbus` surfaces the D-Bus error name (`org.freedesktop.systemd1.Error.NoSuchUnit`), while `busctl` prints only the message (`Call failed: Unit <name> not loaded.`) with a non-zero exit status.
