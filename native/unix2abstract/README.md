# unix2abstract

## What
An LD_PRELOAD shim (`unix2abstract.c`, guest glibc, aarch64) that rewrites
AF_UNIX path sockets under `$LODOS_U2A_PREFIX` (`:`-separated prefixes,
default `/tmp/xdg`) into abstract sockets `"\0<path>"`. It wraps `bind` and
`connect` via `dlsym(RTLD_NEXT, ...)` and has special cases that map known
listener names (e.g. `lodos-wayland-0`, `lodos-lodos-wl`) to fixed abstract
names. The Rust crate (`src/lib.rs`) exports nothing; it exists only so the
host `cargo clippy -D warnings` gate covers this directory.

## Why
Workaround for R13: on the phone the shell uid cannot create sock_file sockets
in `/data/local/tmp`, so path sockets there fail; abstract sockets avoid the
filesystem entirely.

## Build
The shim itself is built by `scripts/phone-desktop.sh` with NDK clang,
header-free (types are declared inline in the C file):

    clang --target=aarch64-linux-gnu -O2 -Wall -fPIC -shared -nostdlib \
      -fno-builtin -fuse-ld=lld -o build/u2a/libunix2abstract.so \
      native/unix2abstract/unix2abstract.c

The crate is linted with `cargo clippy -D warnings` (host gate only; no code).

## Test
No unit tests; the shim is exercised end-to-end by the phone scripts (pushed to
`/usr/local/lib/lodos/libunix2abstract.so` and used via `LD_PRELOAD`), with
`cargo clippy -D warnings` as the host-side check for this directory.

## Used by
`scripts/phone-desktop.sh` (build), `scripts/guest-init.sh`,
`scripts/phone-phosh-gpu.sh`, `scripts/phone-gpu-ladder.sh`,
`scripts/tablet-phosh-gpu.sh` and other phone/tablet GPU-session scripts,
which set `LODOS_U2A_PREFIX=/run/host-xdg` and preload the shim.