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
- Since no C deps, a musl static link should be feasible once a musl linker is available. Unverified.

## Notes

- Tests are unit/integration on the host only. Guest smoke test is T-C in docs/research/systemd1-dbus-shim.md §5.
- Upstream code unchanged; T-B (StartTransientUnit / SetEnvironment patch) is the next step.
