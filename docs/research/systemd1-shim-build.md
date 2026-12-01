# systemd-user-shim host build (T298)

Pinned upstream: `https://github.com/glaulher/systemd-user-shim` @ `de32c7883fbc8a22c07085bdcad0e20000c4b156` (GPL-3.0-or-later). Clone: `third_party/src/systemd-user-shim/` (gitignored). Upstream not modified. Row in THIRD_PARTY.md.

## Host `cargo test` (x86_64-unknown-linux-gnu, cargo 1.97.1)

- Result: PASS, exit 0. 15 tests in 3 test binaries (2 + 3 + 10), 0 failures. Wall time ~18 s (cold).
- Run: `cd third_party/src/systemd-user-shim && cargo test -q`

## Release build (host)

- `cargo build --release` OK.
- Binary `target/release/systemd-user-shim`: 6,317,672 bytes (6.3 MB), dynamically linked (glibc).
- Transitive crates: 79 (`cargo tree -e normal`, unique).
- Direct deps: `clap 4.6.9`, `libc 0.2.191`, `shlex 2.0.1`, `tokio 1.54.1` (full), `tracing 0.1.44`, `tracing-subscriber 0.3.23`, `zbus 6.5.0`.
- No C `-sys` crates; only `linux-raw-sys` (pure Rust, from rustix). No system libs needed to build.

## aarch64 cross feasibility

- `rustup` has `aarch64-unknown-linux-musl` installed. `cargo check -q --target aarch64-unknown-linux-musl`: PASS, exit 0 (~11 s). Type-check only.
- Not done: link. No aarch64 Linux linker (`aarch64-linux-gnu-gcc` / `aarch64-linux-musl-gcc`) on PATH. NDK 30 (`~/development/android/ndk/30.0.16248370`) has aarch64-linux-android clang, which targets bionic, not the Linux guest. Linking a musl/glibc aarch64 binary needs a separate toolchain: follow-up, not blocking.
- Musl static link: verified in T302 (see below).

## Notes

- Tests are unit/integration on the host only. Guest smoke test is T-C in docs/research/systemd1-dbus-shim.md §5.
- Upstream code unchanged; T-B (StartTransientUnit / SetEnvironment patch) is the next step.

## aarch64 static build (T302)

- Script: `scripts/build-systemd-shim.sh` -> `build/systemd-user-shim-aarch64` (gitignored).
- Target `aarch64-unknown-linux-musl`, linker `rust-lld`, `-C target-feature=+crt-static -C relocation-model=static` (same recipe as `scripts/build-init.sh`). No NDK, no sudo, no musl-gcc.
- Source: third_party clone at `ec297a3` (pinned `de32c78` + patch 0001 StartTransientUnit/SetEnvironment). Script refuses to build if patch 0001 is missing.
- Result: `ELF 64-bit LSB executable, ARM aarch64, statically linked`, 6.77 MB, build ~23 s.
- Run under qemu-aarch64: not run (qemu-aarch64 not installed). Guest smoke test still pending (T-C).

## Bus selection / Exec args (T305)

- Upstream `src/lib.rs`: only CLI flag is `-d/--debug` (optional). No bus flag, no `--user`.
- Bus: `zbus::connection::Builder::session()` -> reads `DBUS_SESSION_BUS_ADDRESS` (fallback `$XDG_RUNTIME_DIR/bus`). dbus-daemon sets it for D-Bus-activated services.
- Therefore `Exec=/usr/local/bin/systemd-user-shim` with no args is correct. Absolute path satisfies D-Bus activation. No change to SERVICE_FILE.
- Test `SystemdUserShimTest` asserts the Exec line. `orch/accept/T305.sh` PASS (4/4 tests, 0 failures).
- Not verified on a live guest bus (needs T-C smoke test).
