# lodos-audio-relay

## What
A tiny Rust binary (`src/main.rs`, single file, only dependency: `libc`) that
bridges a FIFO to a Unix domain socket. Usage:
`lodos-audio-relay --fifo <path> --sock <path|@abstract>`. It opens the FIFO
read-only, non-blocking, reads up to 8 KiB chunks and forwards them to the
socket with `MSG_NOSIGNAL | MSG_DONTWAIT`. The socket name may be a filesystem
path or an abstract `@name` socket. If the socket is unavailable or breaks, it
reconnects every 200 ms; a partial write or backpressure drops the rest of that
chunk and keeps going (the FIFO reader keeps draining).

## Why
Inside the LodOS guest, PulseAudio writes captured PCM to
`/run/lodos/pulse/sink.fifo`, but the Android host app expects a Unix stream
socket (`/run/lodos/audio.sock`) that it binds in the guest's namespace. This
relay does the FIFO -> socket forwarding without extra processes; the guest
launcher uses it in preference to `socat` when the binary is present
(`scripts/guest/audio-start.sh`).

## Build
Cross-builds to static musl binaries for both guest and Android guest archs:

```
bash scripts/build-audio-relay.sh
```

This runs `cargo build --release --target <arch>-unknown-linux-musl` with
static crt for `x86_64` and `aarch64`, installs the result to
`build/audio-relay/<arch>/lodos-audio-relay`, and verifies it is statically
linked. Plain `cargo build --release` also works for local/host use.

## Test
Unit tests (argument parsing, filesystem vs abstract socket names, bounded
200 ms reconnect delay) run via:

```
cargo test --locked
```

`scripts/ci-native.sh` includes `lodos-audio-relay` in its crate list and runs
the same tests in CI.

## Used by
- `scripts/guest/audio-start.sh` — guest launcher runs the relay between
  PulseAudio's `sink.fifo` and the host socket `/run/lodos/audio.sock`
  (falls back to `socat` when the relay binary is absent).
- `scripts/build-audio-relay.sh` — builds the static binaries.
- `scripts/stage-jnilibs.sh` + `android/app/build.gradle.kts` — the aarch64
  binary is packaged into the APK as `liblodos_audio_relay.so` (an executable
  extracted to the app's native library dir) and referenced via
  `LODOS_AUDIO_RELAY`.