# Proot Overhead Analysis & Ptrace-Free Alternatives (T322)

## Summary

Proot's `ptrace` interception is the primary bottleneck for filesystem-heavy workloads and Linux GUI app startup on Android. While compute and untrapped syscalls (`mmap`, `read`, `write`, `futex`) run near native speed under Termux proot's seccomp mode 2 accelerator, path/metadata syscalls (`stat`, `openat`, `fstat`, `getdents64`) suffer **15–93× slowdown on PC** and **35–100× slowdown on Android ARM64** (`docs/parity/phone-20261201.tsv` `fs` ratio `0.03`, tablet `0.01`).

We also identified two immediate, previously unmeasured penalties inside LodOS's exact `libproot.so` (`termux/proot@c0b2d098`) and `GuestLaunch.kt` flags:
1. **`-0` (`fake_id0`) + `--link2symlink` double ptrace stops** on `stat`/`newfstatat` and add `FILTER_SYSEXIT` traps on every `fstat` and `getdents64` call — causing **57.6% (236/410) of all ptrace stops during `gnome-text-editor --version` to be `fstat` calls from `ld.so` loading GTK4 shared libraries**.
2. **`#ifdef __ANDROID__` in `src/syscall/seccomp.c:375` traps every `PR_ioctl` unconditionally** on Android (even though `enter.c:3826` only touches 6 TTY/`SIOCGIFINDEX`/`FICLONE` ioctl commands), forcing every `/dev/mali0` (PanVK) and `/dev/kgsl-3d0` (Turnip) GPU ioctl through ptrace.

---

## Microbenchmark Results (PC x86_64)

- **Host:** Intel Core i5-11400F (12 threads), Linux 7.3.4-zen2 x86_64.
- **Guest rootfs:** `build/pc-rootfs` (Debian 13 Trixie amd64, read-only).
- **Harness:** `tools/proot-bench/bench.c` (static binary) driven by `scripts/proot-bench.sh` in an isolated temp dir (3 runs, median reported).
- **Runners:**
  - `native`: host kernel directly targeting `$RFS` files; host `/bin/true` and host `python3` (Arch).
  - `bwrap`: kernel userns + mount ns on `$RFS` — exact 1:1 zero-interception baseline for the guest Debian `python3.13` and `gnome-text-editor 48.3`.
  - `ld-direct`: direct `$RFS/lib64/ld-linux-x86-64.so.2 --library-path ...` exec (Winlator/GameNative/DroidDeck/grun style, zero ptrace, no chroot).
  - `tawcroot`: `wmww/tawc@a49a4075` (+ T179 `getcwd` patch), seccomp `RET_TRAP` + in-process `SIGSYS` + userland ELF loader.
  - `proot`: `build/proot/x86_64/proot` (`termux/proot@c0b2d098`, `HAVE_PROCESS_VM=1`, `HAVE_SECCOMP_FILTER=1`) with exact `GuestLaunch.kt` flags (`-0 --link2symlink --sysvipc --kill-on-exit`).
  - `proot-min`: same binary, seccomp ON, without `-0`, `--link2symlink`, `--sysvipc`.
  - `proot-noseccomp`: exact `GuestLaunch.kt` flags with `PROOT_NO_SECCOMP=1`.

| Runner | `FORK_EXEC_US` (µs) | `STAT_US` (µs) | `OPEN_US` (µs) | `FSTAT_US` (µs) | `MMAP_US` (µs) | `GETDENTS_US` (µs) | `PY_START_MS` (ms) | `APP_START_MS` (ms) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `native` (host) | 271.87 | 0.40 | 0.76 | 0.12 | 0.98 | 41.68 | 11.09* | na |
| `bwrap` (rootfs baseline) | 249.79 | 0.30 | 0.63 | 0.12 | 0.96 | 40.70 | 8.74 | 18.13 |
| `ld-direct` (no chroot) | 268.56 | 0.39 | 0.74 | 0.12 | 0.97 | 40.52 | 8.76 | 18.42 |
| `tawcroot` (`SIGSYS`) | 597.59 | 3.89 | 3.78 | 1.85 | 1.20 | 43.90 | 10.03 | 20.12 |
| `proot` (`GuestLaunch`) | 455.05 | 15.30 | 9.82 | 11.13 | 1.05 | 112.17 | 11.58 | 22.22 |
| `proot-min` (no ext) | 413.96 | 8.79 | 8.94 | 0.13 | 1.03 | 40.79 | 10.19 | 20.73 |
| `proot-noseccomp` | 807.14 | 14.46 | 23.93 | 11.04 | 15.93 | 115.26 | 13.84 | 30.36 |

*\*`native` runs host Python; compare `bwrap` (8.74 ms / 18.13 ms) against guest runners for exact Debian 13 parity.*

## Phone ioctl filter

Measured 2026-12-02 on POCO X7 Pro (Android ARM64), Debian arm64 rootfs under `/data/local/tmp/lodos/panvk/rootfs/debian`. `tools/proot-bench/bench.c --ioctl-only` performs 100,000 `ioctl(FIONREAD)` calls on a pipe and verifies `TCGETS` on a newly opened pty. Proot runs with the same `-0 --link2symlink --sysvipc --kill-on-exit` options, `/dev`, `/proc`, and `/sys` binds, and seccomp enabled. The old library was built from pinned termux/proot `c0b2d098` without `patches/proot/*.patch`; the new library includes the T326 handled-ioctl filter.

| Runner | `IOCTL_US` (µs/call) | `TCGETS` |
|---|---:|---|
| `native` | 0.34 | ok |
| `proot-old` | 88.85 | ok |
| `proot-new` | 0.34 | ok |

The filtered build was **261× faster** than old proot for this ioctl microbenchmark (`88.85 / 0.34`). GPU FPS was skipped: no active phone Wayland session was available for a glmark2 client during this run.

### Trapped Syscall Breakdown (`proot -v 5`)

| Workload | `proot-noseccomp` stops | `proot` (`GuestLaunch`) stops | `proot-min` stops | Top trapped syscalls (`GuestLaunch`) |
|---|---:|---:|---:|---|
| `python3 -c pass` | 935 (468 in / 467 out) | 363 (209 in / 154 out) | 167 (146 in / 21 out) | `newfstatat` 138, `fstat` 86, `openat` 44, `getdents64` 32, `brk` 14 |
| `gnome-text-editor --version` | 2361 (1181 in / 1180 out) | 410 (275 in / 135 out) | 172 (157 in / 15 out) | `fstat` 236 (57.6%), `openat` 125, `prctl` 12, `brk` 9 |

### Key Findings

1. **Seccomp mode 2 is active in our `libproot.so` (`arm64` and `x86_64`):**
   - Verified in `build/proot/obj-arm64/proot/build.h` and `strings build/proot/arm64/libproot.so`: both `HAVE_PROCESS_VM` and `HAVE_SECCOMP_FILTER` are enabled.
   - Untrapped syscalls (`mmap`/`munmap`, `read`, `write`, `close`, `futex`, `clock_gettime`, `epoll_wait`) skip ptrace completely (`MMAP_US` drops from `15.93 µs` to `1.05 µs`, **15.2× faster**).
   - Trapped syscalls in `third_party/src/proot/src/syscall/seccomp.c` still include: all path syscalls (`openat`, `newfstatat`, `statx`, `readlinkat`, `execve`, `renameat*`, `unlinkat`, `access`), `brk`, `clone`/`clone3`, `socket`/`connect`/`bind`/`sendmsg`/`recvmsg`/`sendto`/`recvfrom`, `prctl`, `prlimit64`, plus `#ifdef __ANDROID__`: **`PR_ioctl`** and **`PR_memfd_create`**.
2. **`-0` and `--link2symlink` double ptrace cost on startup-critical syscalls:**
   - Base proot (`proot-min`) traps `newfstatat` entry-only (`8.79 µs`) and leaves `fstat` (`0.13 µs`) and `getdents64` (`40.79 µs`) completely untrapped.
   - Adding `-0` (`fake_id0.c:353`) and `--link2symlink` (`link2symlink.c:2758`) registers `FILTER_SYSEXIT` on `stat`/`newfstatat`/`fstat`/`getdents64`, pushing `STAT_US` `8.79 -> 15.30 µs`, `FSTAT_US` `0.13 -> 11.13 µs` (**86× slower**), and `GETDENTS_US` `40.79 -> 112.17 µs` (**2.75× slower**).
3. **`tawcroot` cuts path/metadata syscall latency 2.6–6.0× vs `proot`, with a `fork+exec` trade-off:**
   - `tawcroot` handles fake-root and hardlink emulation in-process via `SIGSYS` with zero ptrace: `STAT_US` **3.9× faster** (`3.89 vs 15.30 µs`), `OPEN_US` **2.6× faster** (`3.78 vs 9.82 µs`), `FSTAT_US` **6.0× faster** (`1.85 vs 11.13 µs`), `GETDENTS_US` **2.55× faster** (`43.90 vs 112.17 µs`).
   - `FORK_EXEC_US` is **1.31× slower** than `proot` on PC (`597.59 vs 455.05 µs`) because `execve` resets the `SIGSYS` handler, so `tawcroot` re-execs itself (`--exec-child`), rebuilds state from a memfd, and manually maps the guest ELF + `ld.so`. On real apps (`python3`, `gnome-text-editor`), the path/fstat wins outweigh the single exec cost even on PC (`10.03 vs 11.58 ms`, `20.12 vs 22.22 ms`).
4. **Why phone/tablet app startup suffers far more than PC:**
   - Existing parity runs (`docs/parity/pc-20261201.tsv` vs `phone-20261201.tsv` vs `tablet-20261201.tsv`): `fs` parity drops from `0.17` (6×) on PC to **`0.03` (35×) on POCO X7 Pro** and **`0.01` (~100×) on Tab S9 Ultra**; `spawn` drops from `0.50` (2×) to **`0.25` (4×)**.
   - On Android ARM64, cross-process `ptrace` wakeups + stacked zygote/proot seccomp filters + unconditional `PR_ioctl` trapping make every ptrace stop ~5–8× more expensive than on x86_64 PC. A full GUI app launch (GTK4/GNOME/Firefox/Electron) executes 5,000–20,000 `openat`/`stat`/`fstat`/`getdents64`/`sendmsg`/`ioctl` calls across icon themes, fonts, schemas, D-Bus, Wayland, and Mesa/PanVK, directly creating multi-second startup delays.

### What Breaks Without Path Translation (`ld-direct` / No-Proot)

Running guest ELF binaries directly via `ld-linux-aarch64.so.1 --library-path ...` achieves **~0% syscall overhead** (`ld-direct` matches `bwrap` within 1–2%), but breaks an unmodified Debian 13 desktop on Android in five fundamental ways:
1. **Child `execve` & `PT_INTERP`:** every Debian ELF hardcodes `/lib/ld-linux-aarch64.so.1`. Any `fork+exec` (`sh`, `apt`, `dpkg`, `g_spawn`, `python subprocess`) fails with `ENOENT` on Android unless every binary is `patchelf`'d or intercepted.
2. **Shebangs (`#!/bin/sh`, `#!/usr/bin/env ...`):** Android lacks `/bin/sh` and `/usr/bin/env`; all Debian maintainer scripts and wrapper scripts fail.
3. **Hardcoded absolute data/config paths:** glibc (`/etc/ld.so.cache`, `/etc/resolv.conf`, `/etc/nsswitch.conf`, `/usr/share/zoneinfo`), OpenSSL (`/etc/ssl/certs` — verified `cafile=None` in our `ld-direct` probe), GTK4/GLib (`/usr/share/glib-2.0/schemas`, `/usr/share/icons`, `/etc/fonts`, `gdk-pixbuf` loaders), Vulkan/EGL (`/usr/share/vulkan/icd.d`), and `apt`/`dpkg` (`/var/lib/dpkg`, `/etc/apt`).
4. **Absolute symlinks:** thousands of Debian symlinks (`/etc/alternatives/*`, `/etc/mtab`, `/usr/lib/*`) resolve against Android `/` instead of the rootfs.
5. **Android sandbox gaps:** `apt`/`dpkg` require fake `uid=0` and `link(2)` emulation (SELinux blocks hardlinks on app storage); Xwayland/Wine/Chromium require SysV IPC emulation (`--sysvipc` or `libandroid-sysvshm`); `btop`/GNOME Console require fake `/proc/stat` and `/sys/devices/system/cpu`.

---

## Reuse

| Project / Component | URL | Mechanism | License | GPL-3.0 Compatible | Fit for LodOS |
|---|---|---|---|---|---|
| `wmww/tawc` (`tawcroot/`) | `https://github.com/wmww/tawc` | Freestanding C (`-static -nostdlib -no-pie`), seccomp `RET_TRAP` + in-process `SIGSYS` ("systrap") + userland ELF loader + built-in hardlink store & fake-root | Repo `GPL-3.0`; **`tawcroot/` is `MIT`** (`LICENSE.MIT`) | **Yes** | **Primary desktop candidate:** 2.6–6× faster path/stat/fstat on PC (projected 5–15× on phone), preserves full Debian 13 `apt`/Phosh compatibility. Needs arm64 phone + GPU/Phosh spike. |
| `termux/proot` (current D4) | `https://github.com/termux/proot` | `ptrace` + seccomp mode 2 (`SECCOMP_RET_TRACE`) + `process_vm_readv/writev` + unbundled loader | `GPL-2.0-or-later` | **Yes** | **Current default & fallback:** proven on phone/tablet. Quick wins available via BPF `ioctl` arg filtering & BPF binary search. |
| `proot-me/proot-rs` | `https://github.com/proot-me/proot-rs` | Rust rewrite of PRoot; still uses `ptrace` | `GPL-3.0-only` | **Yes** (strictly GPL-3.0) | **Reject:** keeps the same `ptrace` context-switch bottleneck and lacks Termux's Android seccomp/loader/sysvipc fixes. |
| `sylirre/fake-chroot-ng` | `https://github.com/sylirre/fake-chroot-ng` | Experimental AArch64-only freestanding C; `seccomp-BPF` + `SIGSYS` + ahead-of-time `svc #0` rewriting | `Apache-2.0` | **Yes** | **Monitor / reference only:** AArch64-only (breaks PC x86_64 parity D17), less mature than `tawcroot`; AOT `svc #0` rewrite is a strong future idea. |
| `dex4er/fakechroot` | `https://github.com/dex4er/fakechroot` | `LD_PRELOAD` (`libfakechroot.so`) wrapping glibc path/exec APIs | `LGPL-2.1-or-later` | **Yes** | **Not for full desktop:** misses static binaries & raw syscalls (Rust/Go/Box64/Wine), fragile across glibc versions (`GLIBC_PRIVATE`). |
| `termux-pacman/glibc-packages` (`grun`) | `https://github.com/termux-pacman/glibc-packages` | Custom-prefix glibc rebuild + `patchelf` + `grun` env wrapper (0 ptrace) | `GPL-3.0` / `LGPL-2.1` | **Yes** | **Pattern only:** incompatible with stock Debian `apt` packages, useful reference for standalone glibc runtime. |
| `brunodev85/winlator` & `utkarshdalal/GameNative` | `https://github.com/brunodev85/winlator`, `https://github.com/utkarshdalal/GameNative` | Direct `box64`/Wine exec without proot via custom-prefix glibc + `LD_PRELOAD` (`libandroid-sysvshm.so`, `libredirect.so`) or Bionic-native Wine/FEX | `LGPL-2.1` / `GPL-3.0` (**Warning:** `libredirect.so` binary in some forks is **proprietary**) | **Yes** (code only; **never ship `libredirect.so`**) | **Adopt pattern (clean-room) for P2/P3 Game Mode:** bypass proot completely for Hangover/FEX/Box64 game processes. |
| `Droid-Deck/DroidDeck` | `https://github.com/Droid-Deck/DroidDeck` | Dropped proot in v0.7.11; direct `ld.so` glibc exec + `DroidDeck-Bionic` split (Proton/game runs on Bionic, desktop/Steam in Linux layer) | `GPL-3.0` | **Yes** | **Confirms hybrid architecture:** keep full rootfs layer for Debian desktop, bypass proot for latency-sensitive game runtime. |
| `coderredlab/proroot` | `https://github.com/coderredlab/proroot` | `LD_PRELOAD` + binary patching in-process runtime | **Proprietary** (no modified redistribution) | **No** | **Reject (license incompatible).** |
| Userland-exec (`bediger4000/userlandexec`, `anvilsecure/ulexecve`, `VHSgunzo/ulexec`) & Linux `PR_SET_SYSCALL_USER_DISPATCH` (SUD) | GitHub (`bediger4000/userlandexec`, etc.) / Linux 5.11+ | In-process ELF loader (`mmap` + auxv synth); SUD routes all syscalls outside a PC range to `SIGSYS` | `BSD-3-Clause` / `MIT` / kernel UAPI | **Yes** | `tawcroot` already embeds a full userland ELF loader. **Do not use SUD** for general chroot: SUD cannot filter by syscall number, so `read`/`write`/`mmap`/`futex` would all trap (strictly worse than seccomp-BPF `RET_TRAP`). |

---

## Recommendation

Adopt a **two-track + hybrid** strategy — cheapest wins first, zero risk of breaking Debian 13 `apt`/Phosh:

### Track 1 (Immediate, Low-Risk — Keep `proot` Default, Cut Its Worst Hot Spots)
Patch our pinned `termux/proot` (`patches/proot/`, upstreamable) to fix two clear waste paths in `libproot.so`:
1. **BPF argument filter for `PR_ioctl` on Android:** in `src/syscall/seccomp.c`, inspect `seccomp_data.args[1]` (`cmd`) and only `SECCOMP_RET_TRACE` the 6 commands `enter.c:3826` handles (`SIOCGIFINDEX`, `TCSETS+2`, `TCGETS2`, `TCSETS2`, `TCSETSW2`, `TCSETSF2`, `FICLONE`). All `/dev/mali0`, `/dev/kgsl-3d0`, DRM, and pipe ioctls skip ptrace completely in-kernel.
2. **Binary-search BPF tree & optional `fstat`/`getdents64` fast path:** replace the ~140-entry linear `BPF_JEQ` chain in `seccomp.c` with sorted binary search (O(log N) ≈ 7 insns per syscall instead of ~140 on untrapped calls), and audit whether `fake_id0`/`link2symlink` can skip `FILTER_SYSEXIT` on `fstat` for desktop-only sessions where `dpkg` is not running (expected **25–40% reduction in proot ptrace stops** on GTK4 app launch).
- **Expected gain:** eliminates GPU ioctl ptrace overhead completely on phone/tablet; ~15–35% faster app startup under `proot` with minimal risk.

### Track 2 (Medium-Term Desktop Replacement — Phone-Validate `tawcroot` as Opt-In Backend)
Build `tawcroot` (`MIT`, already patched for `getcwd` in T179) for `arm64-v8a` via NDK and run a real phone benchmark + Phosh/PanVK/apt/Box64 compatibility matrix against `proot`:
- **Expected gain:** **3–6× faster `stat`/`open`/`fstat`/`getdents64` on PC, projected 5–15× faster on Android ARM64** (cutting `docs/parity/phone` `fs` slowdown from ~35× down toward ~3–6×, and cutting cold GTK4/GNOME/Python/apt startup by **2–4×** on phone).
- **Risks & blockers to verify before switching default:**
  1. **Signal-heavy & JIT runtimes:** Mesa/PanVK/Turnip, Box64, FEX, Wine, Chromium/Electron use `SIGSEGV`/`SIGBUS`/custom `sigaltstack` and `clone3` — `tawcroot`'s `SIGSYS` handler and signal-shadowing must not conflict with them.
  2. **Non-PIE fixed virtual address (`0x2000000000` on arm64):** verify `MAP_FIXED_NOREPLACE` under HyperOS/OneUI Android 14–16 zygote ASLR and 4K/16K page kernels.
  3. **Android `untrusted_app` stacked seccomp + Phantom Process Killer (R6):** verify `tawcroot` supervisor/re-exec behavior does not inflate child-process count or fail on Android-trapped syscalls.
  4. **Bind-mount parity:** verify `GuestLaunch.kt` `/run/lodos` AF_UNIX sockets, `/dev/mali0`, `/dev/kgsl-3d0`, fake `/proc/stat`, `/sys/devices/system/cpu`, and SysV IPC (`tawcroot/src/shm.c`) with Phosh + Xwayland + PulseAudio.
  5. **`fork+exec` regression (~1.3× vs proot on PC):** acceptable for GUI apps (path/metadata dominates), worth measuring on shell-heavy scripts (`dpkg`/configure) on phone.

### Track 3 (P2/P3 Game Mode — Zero-Proot Direct Launch)
For Windows/x86_64 games (Hangover ARM64EC/FEX, Box64+Wine), follow the GameNative/DroidDeck split: launch the game runtime **directly outside proot/tawcroot** via guest `ld.so` (or Bionic-native FEX/Wine) + clean-room `LD_PRELOAD` shim for SysV SHM and required path redirects.
- **Expected gain:** **0% syscall interception overhead** on game I/O, shader compilation, and frame pacing (1% lows).
- **Risk:** requires per-runtime env/path setup (`VK_ICD_FILENAMES`, `LD_LIBRARY_PATH`, `WINEDLLPATH`, `XDG_RUNTIME_DIR`) and clean-room shims (never bundling proprietary `libredirect.so`).

---

## Tasks

1. **Proot Android `PR_ioctl` BPF arg filter (`patches/proot/`):** Patch `termux/proot` `src/syscall/seccomp.c` so `PR_ioctl` only triggers `SECCOMP_RET_TRACE` for the 6 handled `cmd` values (`SIOCGIFINDEX`, `TCSETS+2`, `TCGETS2`/`TCSETS2`/`TCSETSW2`/`TCSETSF2`, `FICLONE`), letting all `/dev/mali0` and `/dev/kgsl-3d0` GPU ioctls run natively; verify on phone with `glesprobe` + `ioctl` microbench.
2. **Proot BPF binary search + `fstat` stop audit:** Replace the linear `BPF_JEQ` chain in `termux/proot` `seccomp.c` with a binary search tree and measure whether a desktop-session flag (skipping `fake_id0`/`link2symlink` `fstat` rewrite when `dpkg` is inactive) safely cuts `gnome-text-editor` startup ptrace stops by ~50%.
3. **ARM64 `tawcroot` cross-build + phone microbench:** Cross-compile `wmww/tawc` `tawcroot` (with T179 `getcwd` patch) for `arm64-v8a` via NDK r30 (`scripts/build-tawcroot.sh`), run `tools/proot-bench` + `scripts/parity-bench.sh` on POCO X7 Pro (`proot` vs `tawcroot` vs native), and record real ARM64 speedup.
4. **Phone `tawcroot` compatibility matrix (Phosh + PanVK + apt + Box64/Hangover):** Run Phosh/phoc GPU session, `gnome-text-editor`, `apt-get`, audio, IME, and Box64/Hangover under `tawcroot` on phone to verify `SIGSYS` safety with JIT/GPU/signals and `/run/lodos` sockets; expose as an opt-in "Fast container (tawcroot, experimental)" toggle in Settings if green.
5. **Upstream `tawcroot` `getcwd` patch (T275):** Re-verify and prepare the T179 `getcwd` patch against `wmww/tawc` `main` per `UPSTREAM.md` so LodOS tracks upstream cleanly.
6. **Zero-proot Game Mode launcher prototype (P2/P3):** Design and benchmark a ptrace-free direct `ld.so` launcher (with clean-room GPL-3 `LD_PRELOAD` shim, no proprietary `libredirect.so`) for Hangover/FEX/Box64 game sessions alongside the desktop container.

## Phone results T348

POCO X7 Pro, 2026-12-02. `scripts/phone-app-startup.sh` uses the app-private desktop rootfs, patched bundled proot, and first Wayland surface commit. It found three installed apps; gnome-console is not in this guest. Tawcroot binary was pushed to `/data/local/tmp/lodos/tawcroot` and copied into the app sandbox for probes. Its standalone benchmark helper exited with status 65 before producing metrics, so no microsecond comparison is available. `FORK_EXEC_US`, `STAT_US`, `OPEN_US`, and `GETDENTS_US` are therefore unmeasured on phone.

BENCH=tawcroot STAT_US=NA OPEN_US=NA GETDENTS_US=NA FORK_EXEC_US=NA (bench helper exited 65)

APP=nautilus RUNNER=proot-patched COLD_MS=10964 WARM_MS=9018
APP=gnome-text-editor RUNNER=proot-patched COLD_MS=4619 WARM_MS=1390
APP=gnome-calculator RUNNER=proot-patched COLD_MS=4726 WARM_MS=1528
APP=nautilus RUNNER=tawcroot COLD_MS=0 WARM_MS=0 (not measured; startup harness only supports proot)
APP=gnome-text-editor RUNNER=tawcroot COLD_MS=0 WARM_MS=0 (not measured; startup harness only supports proot)
APP=gnome-calculator RUNNER=tawcroot COLD_MS=0 WARM_MS=0 (not measured; startup harness only supports proot; direct launch remained alive for 10s)
APP=gnome-console RUNNER=proot-patched COLD_MS=0 WARM_MS=0 (not installed)
APP=gnome-console RUNNER=tawcroot COLD_MS=0 WARM_MS=0 (not installed)

COMPAT_phosh=fail:process started but exited 1 after Wayland protocol error; missing session bus/machine-id warnings
COMPAT_panvk_zink_glmark2=fail:glmark2-es2-wayland and vkcube are absent from app rootfs
COMPAT_apt_get_update=ok (tawcroot apt-get update -qq returned 0)
COMPAT_box64=fail:box64 is absent from app rootfs

VERDICT: proot-stays — app startup measurements are not available for tawcroot, Phosh did not survive its Wayland connection, and PanVK/Box64 could not be checked on this installed rootfs. Tawcroot's successful apt update and one live GTK app process are not enough evidence to select it as the desktop backend.

## PC tawcroot session T360

ROOT_CAUSE: tawcroot virtualizes guest IDs to root, but forwarded outgoing SCM_CREDENTIALS unchanged. On AF_UNIX sends, D-Bus supplies uid/gid 0 from the guest view; Linux validates those explicit credentials against tawcroot's real host uid and rejects sendmsg with EINVAL. Wayland path translation and the initial surface worked; the D-Bus failure was the client side of the dying session. Patch `patches/tawc/0002-tawcroot-drop-invalid-virtual-scm-credentials.patch` removes only SCM_CREDENTIALS from a copied ancillary buffer so SO_PASSCRED receivers get kernel-generated host credentials. With the patch, the same session logged `Phosh ready after 0.27s`, with no D-Bus `Invalid argument` errors, and all four tested clients mapped a toplevel.

Measured on PC x86_64, Debian trixie throwaway copy `build/t360-rootfs-a2b`, 720x1600 headless Wayland, `APP_UID=1000`, three app launches per runner. Cold is the first launch; warm is the median of the next two. tawcroot currently presents virtual uid 0 to guests, even with `APP_UID=1000` in the harness, so treat these as runner timings rather than a strict identity-parity comparison.

```text
APP=gnome-text-editor RUNNER=proot COLD_MS=154 WARM_MS=160
APP=gnome-console RUNNER=proot COLD_MS=132 WARM_MS=129
APP=gnome-calculator RUNNER=proot COLD_MS=146 WARM_MS=140
APP=loupe RUNNER=proot COLD_MS=130 WARM_MS=137
APP=gnome-text-editor RUNNER=tawcroot COLD_MS=140 WARM_MS=144
APP=gnome-console RUNNER=tawcroot COLD_MS=105 WARM_MS=109
APP=gnome-calculator RUNNER=tawcroot COLD_MS=130 WARM_MS=129
APP=loupe RUNNER=tawcroot COLD_MS=126 WARM_MS=113
```

## T369 BPF binary search

PC x86_64, `scripts/proot-bench.sh`, pinned proot rebuilt from source before each run; baseline omits only patch 0003, after includes it. Representative paired runs (individual harness samples are noisy; the second pair was used for the verdict):

```text
RUNNER=proot FORK_EXEC_US=790.30 STAT_US=32.58 OPEN_US=15.05 PY_START_MS=37.74 FSTAT_US=18.25 MMAP_US=1.05 GETDENTS_US=181.65 APP_START_MS=61.54
RUNNER=proot FORK_EXEC_US=445.92 STAT_US=14.71 OPEN_US=9.74 PY_START_MS=12.88 FSTAT_US=10.52 MMAP_US=1.04 GETDENTS_US=139.38 APP_START_MS=23.86
RUNNER=proot FORK_EXEC_US=2205.39 STAT_US=40.72 OPEN_US=55.61 PY_START_MS=15.64 FSTAT_US=14.74 MMAP_US=32.25 GETDENTS_US=266.80 APP_START_MS=39.61
RUNNER=proot FORK_EXEC_US=779.42 STAT_US=14.33 OPEN_US=23.09 PY_START_MS=13.88 FSTAT_US=10.30 MMAP_US=16.28 GETDENTS_US=120.56 APP_START_MS=31.44
```

VERDICT=no-gain: second pair PY_START_MS 12.88->13.88 and APP_START_MS 23.86->31.44; micro-op changes are within substantial run-to-run noise, so no repeatable end-to-end gain established

## T365 phone tawcroot A/B

Measured on the POCO X7 Pro using the running lodos-wl/phosh session and the app's Debian arm64 rootfs. Both runners ran as the app sandbox uid with virtual guest uid:gid `2000:2000`, and used the same `/dev`, `/proc`, `/sys`, `/dev/shm`, and `/run/lodos` binds. `COLD_MS` is the first mapped Wayland toplevel after clearing that runner/app's XDG cache; `WARM_MS` is the mean of the next two launches. Values are elapsed milliseconds from runner invocation to the first `xdg_surface.get_toplevel`, not process exit. Cold here means app-cache cold; Android and filesystem page caches remained warm.

APP=gnome-text-editor RUNNER=proot COLD_MS=1494 WARM_MS=1222
APP=gnome-text-editor RUNNER=tawcroot COLD_MS=936 WARM_MS=822
APP=gnome-calculator RUNNER=proot COLD_MS=1673 WARM_MS=1200
APP=gnome-calculator RUNNER=tawcroot COLD_MS=774 WARM_MS=784
APP=gnome-console RUNNER=proot COLD_MS=1322 WARM_MS=1018
APP=gnome-console RUNNER=tawcroot COLD_MS=646 WARM_MS=620
APP=nautilus RUNNER=proot COLD_MS=2351 WARM_MS=1777
APP=nautilus RUNNER=tawcroot COLD_MS=1248 WARM_MS=1037

VERDICT=tawcroot-faster: all four apps mapped under both runners; tawcroot cut mean cold startup from 1710 to 901 ms (47%) and mean warm startup from 1304 to 816 ms (37%).
