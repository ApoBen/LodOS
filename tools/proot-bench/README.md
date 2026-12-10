# proot-bench

Microbenchmark for measuring proot ptrace overhead vs native / bwrap / tawcroot / ld-direct.

## What

- Measures system-call and startup overhead of container runners: native, proot, bwrap, tawcroot, ld-direct.
- Benchmarks:
  - `FORK_EXEC_US`: avg µs per `fork() + execv(/bin/true) + waitpid()`
  - `STAT_US`, `FSTAT_US`: avg µs per `stat()` / `fstat()` on a known path
  - `OPEN_US`: avg µs per `open() + close()` on a known file
  - `MMAP_US`: avg µs per `mmap(4096, MAP_ANON) + munmap()`
  - `GETDENTS_US`: avg µs per `getdents64()` scanning a directory
  - `PY_START_MS`: median ms per `fork+exec` of `python3 -c pass`
  - `APP_START_MS`: median ms per `fork+exec` of an application (gnome-text-editor) with `--version`

Benchmarks are run on `/bin/true`, `/usr/bin/env`, `/usr/lib/os-release`, `/usr/bin`, and `/usr/bin/python3` unless overridden.

## Why

- Compare containerization approaches to pick the one with lowest overhead for LodOS.
- Track changes in runner performance over time (e.g., libproot optimization T326).
- Inform architectural decisions for container/VM integration in Android.
- Used in research (`docs/research/proot-overhead.md`) to quantify proot vs native vs tawcroot on POCO X7 Pro.

## Build

1. Set up a Linux rootfs (Debian/arm64 recommended):
   ```bash
   scripts/pc-guest.sh setup   # writes to $PROOT_BENCH_ROOTFS (default: /data/local/tmp/lodos/panvk/rootfs/debian)
   ```

2. Build bench binary:
   ```bash
   CC=gcc ./scripts/proot-bench.sh
   ```
   This compiles `tools/proot-bench/bench.c` with `$(CC) -O2 -Wall -Wextra` and runs benchmarks with the proot runner.
   The runner and prefix are set via environment variables:
   - `PROOT_BENCH_ROOTFS`: rootfs prefix (default: `/data/local/tmp/lodos/panvk/rootfs/debian`)
   - `PROOT_BENCH_PROOT`: proot binary path (default: `$PROOT_BENCH_ROOTFS/bin/proot`)
   - `PROOT_BENCH_TAWCROOT`: tawcroot binary path
   - `CC`, `FORK_N`, `STAT_N`, etc.: pass-through to `bench.c` options

3. Run manual benchmark:
   ```bash
   ./bench.c --runner proot --prefix $PROOT_BENCH_ROOTFS
   ```

## Test

Automated acceptance scripts run the benchmark as part of regression tests:

- `orch/accept/T322.sh`: basic benchmark run (30m timeout, tail 40 lines on fail).
- `orch/accept/T335.sh`: proot vs proot-fastfstat=1 comparison.
- `orch/accept/T369.sh`: proot benchmark (15m timeout).
- `orch/accept/T374.sh`: proot benchmark with libproot-old vs libproot (15m timeout).
- `orch/accept/T560.sh`: includes `scripts/proot-bench.sh` in its file list.
- `scripts/phone-proot-ioctl-bench.sh`: builds `bench.c` and runs `--ioctl-only` to compare libproot-old vs libproot.

Run checks:
```bash
scripts/proot-bench.sh 2>&1 | grep -E 'RUNNER=|US=' | head -10
```

## Used by

- `scripts/proot-bench.sh`: builds and runs benchmarks on the current runner with optional custom rootfs.
- `scripts/phone-proot-ioctl-bench.sh`: compares libproot-old vs libproot via `--ioctl-only` on phone.
- `orch/accept/T322.sh`, `T335.sh`, `T369.sh`, `T374.sh`: regression tests that invoke `scripts/proot-bench.sh`.
- `docs/research/proot-overhead.md`: documents ARM64 benchmark results on POCO X7 Pro (2026-12-02).
