# proot (`termux/proot`) LodOS patches

- Upstream: https://github.com/termux/proot
- Pinned commit: `c0b2d098469a64a88c0a7e240b1a1dc252988cdb`
- License: GPL-2.0-or-later
- Reuse credit: ported from Local Desktop (`https://github.com/localdesktop/localdesktop.github.io`, commit `ac6295674cc0a2c437f80d71aab9995521274d28`, GPL-3.0-or-later, `patches/build-proot-android/build/proot/src/syscall/seccomp.c`), updated to match the 7 `PR_ioctl` commands handled by `termux/proot@c0b2d098`.

## 0001-seccomp-android-trace-only-handled-ioctls.patch

- **What:** In `src/syscall/seccomp.c`, under `#ifdef __ANDROID__`, replace the unconditional `PR_ioctl` trace rule with `add_trace_ioctl()`, a seccomp-BPF block that loads `seccomp_data.args[1]` (the 32-bit ioctl request code) and returns `SECCOMP_RET_TRACE` only for the seven commands handled in `src/syscall/enter.c` and `src/syscall/exit.c` (`SIOCGIFINDEX`, `TCSETS + 2`, `TCGETS2`, `TCSETS2`, `TCSETSW2`, `TCSETSF2`, and `_IOW(0x94, 9, int)` / `FICLONE`), returning `SECCOMP_RET_ALLOW` for all other ioctls. `start_arch_section()`, `end_arch_section()`, and `set_seccomp_filters()` are updated via `trace_length()` to account for variable per-syscall BPF instruction lengths. Non-Android builds are unaffected.
- **Why:** Upstream `termux/proot@c0b2d098` traces every `PR_ioctl` on Android (`#ifdef __ANDROID__ { PR_ioctl, 0 }`), even though `enter.c`/`exit.c` ignore all commands outside those seven. Every `/dev/mali0` (PanVK) and `/dev/kgsl-3d0` (Turnip) GPU command submission, DRM/DMA-BUF ioctl, and `isatty()` call therefore triggers an unnecessary ptrace stop. Reproduce by running a GPU client or an `ioctl()` microbenchmark under Android `proot -v 5` and observing `ioctl` entries for every unhandled request.
- **Test:** Built arm64 Android `libproot.so` + `libproot-loader.so` cleanly via `scripts/build-proot.sh` (NDK API 29 clang, `-Wall -Wextra`, verified idempotent rerun) and host x86_64 `proot` via `scripts/build-proot-pc.sh`. On-device `/dev/mali0` + `ioctl` benchmark verification is tracked in T327.
- **Upstreamable:** yes (candidate for `termux/proot`). Completely generic Android optimization with no LodOS-specific assumptions; preserves all handled `PR_ioctl` rewrites including `SIOCGIFINDEX` and `FICLONE`. Note: credit Local Desktop if opening an upstream PR.

## What

`0001-seccomp-android-trace-only-handled-ioctls.patch` filters `PR_ioctl` by `seccomp_data.args[1]` on Android so only the 7 ioctl commands actually handled by `enter.c`/`exit.c` trigger `SECCOMP_RET_TRACE`.

## Why

Unconditional `PR_ioctl` tracing on Android forces every `/dev/mali0` and `/dev/kgsl-3d0` GPU ioctl through ptrace.

## Test

Clean NDK arm64 build (`scripts/build-proot.sh`, including idempotent rerun) and PC host build (`scripts/build-proot-pc.sh`); phone runtime verification in T327.

## Upstreamable

Yes — `UPSTREAM.md` row `termux/proot` (status `candidate`), generic fix for `termux/proot`.
