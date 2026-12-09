# lodos-audio

LodOS host audio daemon: receives raw S16LE interleaved PCM over a unix stream socket and hands it to a backend (WAV file on PC, AAudio on Android).

## What
A Rust binary + library crate (`lodos-audio`, GPL-3.0-or-later). Wire format v0: no header, rate/channels fixed by config (default 48000 Hz, 2 ch). Config via env: `LODOS_AUDIO_SOCK` (required socket path), `LODOS_AUDIO_RATE`, `LODOS_AUDIO_CH`, `LODOS_AUDIO_BACKEND=wav|aaudio`, `LODOS_AUDIO_WAV`, `LODOS_AUDIO_WAV_TRIM=1` (trim leading silence), `LODOS_AUDIO_MAX_CLIENTS`. Backends implement the `Backend` trait (`open`/write frames); `WavBackend` writes a WAV file, `AAudioBackend` (feature `android`) plays via NDK AAudio.

## Why
Guest FIFO audio needs a way to reach a real audio output/device on the host without any protocol negotiation: a plain unix socket carrying raw PCM is enough, and the host decides how to render it (WAV capture on PC for testing, AAudio on the phone).

## Build
- PC: `cargo build --release` (in `native/lodos-audio/`); binary at `target/release/lodos-audio`.
- Android arm64: `bash scripts/build-rs.sh native/lodos-audio --features android` (produces `build/rs/arm64/lodos-audio`, staged as `liblodos_audio.so`).

## Test
- Unit/integration tests: `cargo test` (tests/basic.rs uses a mock `Mem` backend over a temp unix socket).
- End-to-end on PC: `bash scripts/pc-audio-test.sh` (guest FIFO -> relay/socat -> daemon -> `build/T049.wav`, prints `AUDIO ok bytes=N`).

## Used by
- `android/app/build.gradle.kts`: builds it with `--features android` and packages `liblodos_audio.so` into jniLibs (also stages `liblodos_audio_relay.so` from the sibling `lodos-audio-relay` crate).
- `scripts/ci-native.sh` (CI build), `scripts/stage-jnilibs.sh` (jniLibs staging), `scripts/pc-audio-test.sh` (host-side daemon for the audio test).