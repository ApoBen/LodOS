# lodos-wine-launcher

## What
A small Rust cdylib (`crate-type = ["cdylib"]`, edition 2021) exposing two JNI
functions for `org.lodos.app.WineLauncher`:
- `execute(cmd: String) -> Int`: builds an `am start` command for
  `org.lodos.app/.WineLauncherActivity` with `--es cmd '<cmd>'` (single-quoted,
  POSIX-style escaping of embedded single quotes) and calls the static method
  `WineLauncherActivity.launch(String)` via JNI.
- `get_wine_path(): String`: returns the guest wine executable path
  `/usr/bin/wine`.

Dependencies: `jni` 0.21, `nix` 0.29 (signal feature), `log` 0.4.

## Why
Processes started from the adb shell run under the shell UID, which cannot bind
AF_UNIX sockets; Wine needs to bind its wineserver socket. Running the command
inside the app process (app UID, e.g. `u0_a123`) bypasses that restriction.
`WineLauncherActivity` (android/app) runs the command with `/system/bin/sh -c`,
in a background thread, logging output to `run/appexec.log` and appending
`APPEXEC_DONE` when finished.

## Build
```sh
cd native/lodos-wine-launcher
cargo build            # or: cargo test
```
The crate produces a `cdylib` for linking into an Android JNI library; it is
not a standalone executable.

## Test
```sh
cargo test
```
Unit tests cover `build_am_cmd` (quoting, single-quote escaping, empty and
special characters) and the `get_wine_path` constant.

## Used by
- `android/app/src/main/java/org/lodos/app/WineLauncherActivity.kt` runs the
  command passed via the `cmd` extra (the activity the JNI `execute` targets).
- The same `am start ... .WineLauncherActivity --es cmd` flow is used directly
  by `scripts/phone-wine.sh` and `scripts/phone-appexec.sh`.
- No Rust caller in-tree loads this crate's JNI symbols yet (grep of native/
  found none).