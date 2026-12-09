# lodos-ime

## What

Guest-side IME bridge client for LodOS (design: `docs/design/ime-bridge.md`, D29).
A Rust crate producing the `lodos-ime` binary plus the `lodos_ime` library.
It connects over an AF_UNIX socket to the Android app's IME bridge
(`$LODOS_IME_SOCK`, default `/run/lodos/ime.sock`), speaks the line-based
protocol (Base64 text payloads, code point offsets, `hello 1` handshake), and
applies the messages to the Wayland compositor via `zwp_input_method_v2` and
`zwp_virtual_keyboard_v1` (feature `wl`). Without the `wl` feature it supports
`--dry-run` only: one `ACT ...` line per decoded app message on stdout.

Modules: `proto` (wire codec), `client` (socket client), `text` (code point <->
byte offset helpers), `keys` (evdev codes + minimal xkb keymap for 6 keys),
`im` (Wayland binding, feature `wl`).

## Why

The Android IME runs in the app on the phone; text fields run in the guest
proot session. The bridge lets a guest Wayland client use the phone keyboard:
the app sends `commit`/`preedit`/`delete`/`key` messages, the guest client
applies them to the focused compositor input method and sends `show`/`hide`/
`surrounding` back. Without it the guest can only use the OSK (D29).

## Build

- Host build (dry-run only): `cargo build --release --locked`
- With Wayland binding: `cargo build --release --locked --features wl`
- Static musl binary for the guest: `scripts/build-lodos-ime.sh <x86_64|aarch64>`
  -> `build/lodos-ime/<arch>/lodos-ime` (checks `file` output is statically linked).

## Test

`cargo test --locked` (also run with `--features wl` by `scripts/ci-native.sh`).
`tests/sock_e2e.rs` starts a fake app socket and checks `lodos-ime --dry-run`
prints the expected `ACT` lines; unit tests cover `text` offset conversion.
On the phone: `scripts/phone-ime-e2e.sh` (needs_phone).

## Used by

- `scripts/build-lodos-ime.sh` builds it; `scripts/ci-native.sh` tests it.
- `scripts/stage-jnilibs.sh` renames the aarch64 binary to `liblodos_ime.so`;
  `android/app/build.gradle.kts` copies it into `jniLibs/arm64-v8a/`.
- `android/app/src/main/java/org/lodos/app/session/ImeBinds.kt` binds the
  `.so` into the guest as `/usr/local/bin/lodos-ime` when `LODOS_IME=1`.
- `scripts/pc-guest-init.sh` installs a systemd service that runs
  `/usr/local/bin/lodos-ime` inside the guest (gated by `lib/keyboard-env.sh`).