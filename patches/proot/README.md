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

## 0002-opt-in-fast-fstat.patch

- **What:** At extension initialization, read `PROOT_FAST_FSTAT` once. When it equals `1`, `fake_id0` and `link2symlink` remove `fstat`/`fstat64` from their syscall filter lists (`link2symlink` keeps `getdents64` filtered so `.l2s.*` entries remain hidden). This avoids both entry and exit ptrace stops for `fstat`/`fstat64`. The default filter tables are unchanged when the variable is absent or has another value.
- **Why:** `fstat` exit rewriting accounts for a large share of ptrace stops during desktop app startup. Fast mode lets these syscalls return without PRoot's exit handler; results expose the underlying uid and link count. This is suitable for desktop apps, but must not be enabled while running `dpkg` or `apt`.
- **Test:** `scripts/build-proot-pc.sh`; `scripts/proot-bench.sh` with and without `PROOT_FAST_FSTAT=1` (record `FSTAT_US` below); rootfs checks with `apt-get --version`, `python3 -c pass`, and default `stat -c %u /etc/passwd`.
- **Upstreamable:** yes (candidate for `termux/proot`); generic opt-in optimization, but preserving fake root metadata is essential for package managers. `gh search code 'PROOT_FAST_FSTAT repo:termux/proot'` returned no matching code.
- **Benchmark:** `scripts/proot-bench.sh`: `RUNNER=proot FSTAT_US=10.39` µs without the flag and `0.13` µs with `PROOT_FAST_FSTAT=1` (80× lower).
- **Session check (T337):** `scripts/proot-fastfstat-check.sh` on `build/pc-rootfs`: `L2S_VISIBLE_OFF=0`, `L2S_VISIBLE_ON=2`, `UID_ON=0`; GTK4 import median `GTK_IMPORT_MS_OFF=100`, `GTK_IMPORT_MS_ON=101` (5 runs each). `VERDICT: UNSAFE_GETDENTS` — fast mode exposes two `.l2s.*` entries in `ls -a`; do not enable it for sessions where directory listings are user-visible.
- **Session check (T355):** getdents64 kept filtered in `link2symlink`; `scripts/proot-fastfstat-check.sh` on `build/pc-rootfs`: `L2S_VISIBLE_OFF=0`, `L2S_VISIBLE_ON=0`, `UID_ON=0`, `IMPORT_KIND=GTK4`, `GTK_IMPORT_MS_OFF=105`, `GTK_IMPORT_MS_ON=105`. `VERDICT: SAFE_FOR_SESSION`.

## 0003-seccomp-bpf-binary-search.patch

- **What:** Sort filtered syscall numbers and emit a balanced classic-BPF `JGE` decision tree, with the existing per-syscall `JEQ`/action blocks at leaves. `PR_ioctl` continues to use the 0001 argument filter unchanged.
- **Why:** The previous linear chain requires comparisons proportional to the syscall's position; a balanced tree reduces lookup depth while preserving the filtered syscall set and trace flags.
- **Test:** `scripts/proot-seccomp-equiv.sh` compares classic-BPF interpreter results for nr 0..450 (`EQUIV_OK=451`); `scripts/build-proot-pc.sh`.
- **Reference:** libseccomp's binary-tree BPF layout (`SCMP_FLTATR_CTL_OPTIMIZE=2`), [src/gen_bpf.c](https://github.com/seccomp/libseccomp/blob/main/src/gen_bpf.c).
- **Upstreamable:** yes (candidate); the generic BPF decision-tree optimization can benefit termux/proot, subject to review of its instruction-size and duplicate-number handling.
