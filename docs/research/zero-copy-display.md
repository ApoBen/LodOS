# Zero-copy display research: wlroots-android-bridge and tawc/tawcroot (T172)

Scope: read-only code review, no device used. Clones live in `build/research/` (not vendored).
- `wlroots-android-bridge`: https://github.com/Xtr126/wlroots-android-bridge (GPL-3.0, checked at HEAD clone, depth 1)
- `tawc`: https://github.com/wmww/tawc (commit `a49a4075228f4801dadc1eee584aed33fe8ea4ce`; project GPL-3.0, `tawcroot/` and other MIT parts per `LICENSE.MIT`, `README.md` "Licensing")

Paths below are relative to those clones.

## Summary

- **wlroots-android-bridge** has the zero-copy idea we want (gralloc buffers handed to SurfaceFlinger), but **the compositor-side code is not in this repo**. The repo is only the Android client app plus AIDL glue. The `ASurfaceTransaction_setBuffer` path lives in the labwc fork (`Xtr126/labwc-android`), which we have not read. Only its README describes it. Treat the zero-copy claim as unverified until that fork is read.
- **tawc** has a working Smithay compositor (same crate family as our `native/lodos-wl`, smithay 0.7) and a rootless syscall interceptor (`tawcroot`, seccomp + SIGSYS, not ptrace). Its buffer path is **not** AHB/ASurfaceTransaction. It uses client-side gralloc via libhybris plus a custom `android_wlegl` protocol, and it explicitly avoids the AHB path.
- Neither project gives us Mali/PanVK support. The bridge is tested only on Intel + iris (x86). tawc targets arm64 with stock Qualcomm/Mali vendor drivers via libhybris.

## 1. wlroots-android-bridge: buffer path, sync, IPC, requirements

**Architecture (README.md "Client application ... architecture"):**
- Termux app_process runs `tinywl` (Kotlin, `tinywl/src/main/java/com/xtr/tinywl/Tinywl.kt`), which loads `liblabwc.so` and calls `runTinywlLoop` (JNI, `tinywl/src/main/cpp/labwc.cpp`, 22 lines: JNI shims only).
- The Android app (`app/src/main/java/com/xtr/tinywl/`) receives binders and starts `SurfaceViewActivity`, which creates an `AndroidExternalSurface` (Compose) per xdg toplevel and calls `mService.onSurfaceCreated(xdgTopLevel, surface)` (`SurfaceViewActivity.kt` ~L76-105).
- Native compositor side (not in repo): wlr_allocator backed by AHardwareBuffer, minigbm/gbm gralloc handle parsing (`cros_gralloc_handle.h`, libdrm `gralloc_handle`), and `ASurfaceTransaction_setBuffer` per window (README.md).

**IPC:** AIDL over binder, not sockets.
- `tinywl/src/main/aidl/com/xtr/tinywl/ITinywlSurface.aidl`: `onSurfaceCreated/Changed/Destroyed(long nativePtr, NativePtrType, android.view.Surface)`. The `Surface` object crosses binder.
- `tinywl/src/main/aidl/com/xtr/tinywl/ITinywlMain.aidl`, `ITinywlInput.aidl`, and `tinywl/src/main/cpp/input-queue.cpp` (222 lines) for input via `InputQueue`.
- Native build: `tinywl/src/main/cpp/CMakeLists.txt` links `binder_ndk` and `nativewindow`. Generated AIDL C++ is in `aidl_shared`.

**Sync:** Not visible in this repo. The Kotlin side never touches fences. Fence handling would sit in the unavailable labwc fork. This is a gap to check.

**Requirements:**
- `app/build.gradle.kts` and `tinywl/build.gradle.kts`: `minSdk = 34` (Android 14), `targetSdk = 36`. The comment in `SurfaceViewActivity.kt` (~L114-118) says `ASurfaceControl_createFromWindow` returns NULL for the root ANativeWindow on Android 15 (issuetracker 320706287), so the design uses per-activity `AndroidExternalSurface` instead.
- Needs Termux-built wlroots/mesa packages (`Xtr126/termux-packages` releases) and `TermuxAm` (module in repo) for launching activities from app_process.
- **Not rootless in the sense we need.** It is rootless for the Android app, but it depends on the Termux environment and an app_process with binder access. It is not run from our proot guest.
- **Proot guest:** unverified. Wayland clients would have to connect to the labwc socket in Termux's filesystem. The README says nothing about proot or chroot guests. The README's chroot/LXC note is only "LXC/chroot integration [x]", with no detail.
- **GPU tested:** Intel (iris, mesa). README: "currently tested with iris on Intel GPU". No Mali, no Adreno, no PanVK, no Turnip.

**Defects noticed (for upstream notes, not for us to fix):**
- `SurfaceViewActivity.kt` ~L92-96: `surface.onChanged { newWidth, newHeight -> mService.onSurfaceChanged(xdgTopLevel, surface = this) }` ignores the new dimensions and passes `this`, which is the composable scope, not the Surface. Likely a bug.

## 2. tawcroot vs proot

**Mechanism:** tawcroot is **not ptrace**.
- `tawcroot/README.md`: "fast rootless chroot via systrap".
- `tawcroot/src/filter_build.c` ~L97 and ~L106: `SECCOMP_RET_TRAP` for the trapped syscall set. The set is generated from the dispatch table (`notes/tawcroot/seccomp-filter.md`).
- `tawcroot/src/handler.c`: SIGSYS handler does path translation and emulation in the faulting process. The tracee does not stop for a tracer.
- `tawcroot/src/loader_exec.c` ~L491-500: execve re-execs tawcroot itself (seccomp filter inherited, no-new-privs).
- Single process (no tracer process). `notes/tawcroot/overview.md`: C with no libc, freestanding, no malloc.

**Claimed speed** (`tawcroot/perf/results.md`, 2026-06-10, x86_64 host, minimal rootfs, 50k iterations, medians, not Android):

| benchmark | native ns | tawcroot | proot | notes |
|---|--:|--:|--:|---|
| stat | 352 | 2,285 | 17,109 | ~7.5x faster than proot |
| open_read_close | 552 | 2,300 | 7,879 | ~3.4x faster |
| create_write_unlink | 2,880 | 6,454 | 16,138 | ~2.5x faster |
| fork_exec_wait | 165,430 | 407,786 | 379,614 | **tawcroot ~7% slower than proot** |

The README (`tawcroot/README.md`) and `notes/proot.md` ~L86 say proot is 5-10x slower than chroot. The fork/exec gap is the risk for Debian+Phosh startup (many execs).

**Compatibility risks for Debian+Phosh:**
- Phantom process killer on Android 12+ (tawc README): processes past ~32 may be killed. Their fix: developer option "Disable child process restrictions" (Android 14+). Our onboarding already has R6 (phantom killer) in ai.md.
- Filter is static: `SECCOMP_RET_TRAP` for a fixed list, anything outside the list runs native. Syscalls we use (`io_uring`, `memfd`, `userfaultfd`, `pidfd`, `clone3`) must be checked against `tawcroot/src/filter.c` before assuming they work.
- SIGSYS handler is async-signal-safe C with no libc. Glibc guests with heavy signal use (Mesa, Wine, box64) may hit emulation gaps. The tawcroot test suite (`tawcroot/tests/`) is the place to check.
- Single-process design means no real sandboxing. Acceptable for us (we trust the guest) but worth noting in `docs/`.
- Tests were run only on host x86_64 for perf; device numbers are not in the repo.

**Relevance:** tawcroot could replace our proot launch path (D4, R5 "fex under proot"). It does not solve display. Benefit is mainly CPU in path-heavy workloads (apt, GTK startup). Fork-heavy workloads are no better.

## 3. Mapping to LodOS and plan

**Our current state (from ai.md and code):**
- Display: `android/app/src/main/java/org/lodos/app/DisplayActivity.kt` plus `native/lodos-wl` (smithay 0.7, `wayland_frontend`). Guest Wayland via wl_shm copies, about 40 FPS (per the task brief).
- GPU: D30 PanVK-kbase in guest (phone lane, T171), zink on top. `native/vk-bridge/icd/wsi_wayland.c` does guest-side WSI with readback + wl_shm; R17/R23 note AHB zero-copy is pending.
- D18: WSI lives guest-side. Host never sees WSI.

**What to reuse, and where:**

1. **tawc compositor glue (MIT/GPL, Smithay):** `compositor/src/wlegl.rs` (android_wlegl protocol, buffer import), `compositor/src/gl_import.rs` (`eglGetNativeClientBufferANDROID` + `eglCreateImageKHR` + `glEGLImageTargetTexture2DOES` for AHB textures), `compositor/src/render.rs`. This is the closest existing code to what `lodos-wl` needs for importing client buffers as GL textures. Our `lodos-wl` already uses the same smithay family. Reuse the import logic, not the whole compositor.
2. **wlroots-android-bridge Kotlin surface flow:** `SurfaceViewActivity.kt` `AndroidExternalSurface` pattern (one `Surface` per guest toplevel handed to native via binder). Our `DisplayActivity.kt` is single-surface; this would only matter for multi-window later (D17 phosh is single-session).
3. **wlroots-android-bridge native zero-copy:** do **not** reuse yet. Need the labwc fork's `ASurfaceTransaction` code first. Also its gralloc handle parsing is minigbm-specific (`cros_gralloc_handle.h`); Mali gralloc format differs (R11, Mali DMA_BUF export broken, export only via AHB).
4. **tawcroot:** candidate replacement for proot under D4. Needs a Mali-device spike (phone, not PC). Not a display task.

**Recommended path for zero-copy (in order):**
- The T142 AHB idea is still the right target: guest-side WSI exports AHB-backed images, sends the AHB fd over the bridge, and `lodos-wl` imports it as a `GlesTexture` (same as tawc `gl_import.rs`). Compositing stays GPU-side.
- ASurfaceTransaction presentation (bridge) is an alternative for the final hop to SurfaceFlinger. It saves one composition pass but needs the labwc fork to be read first.
- Keep wl_shm as fallback (tinting per tawc AGENTS.md convention is optional for us).

**Estimated effort (rough, reading-based):**
- Read labwc-android fork (sync/fence/ASurfaceTransaction): 0.5 day.
- AHB import spike in `lodos-wl` from tawc `gl_import.rs`: 2-4 days, phone lane.
- Guest WSI AHB export via vk-bridge/PanVK: 1-2 weeks, depends on T171.
- tawcroot evaluation as proot replacement: 1 week (build for aarch64, run Debian+Phosh startup, compare apt/startup times, check syscall coverage).

**Proposed task titles (priority order):**
1. `T173 AHB import spike: lodos-wl imports AHardwareBuffer as GlesTexture (port tawc gl_import.rs), phone, accept = colored AHB frame on screen`
2. `T174 Read labwc-android ASurfaceTransaction path (fences, sync); docs/research/zero-copy-display-labwc.md`
3. `T175 Guest WSI AHB export: vk-bridge/PanVK allocates AHB-backed images, passes fd, host imports (depends T171, T173)`
4. `T176 tawcroot spike: build aarch64, run proot-equivalent Debian+Phosh start, record syscall gaps and time vs proot`
5. `T177 Multi-window per toplevel SurfaceView (only if phosh needs it; low priority)`

**Licensing note:** tawc `tawcroot` is MIT; full project GPL-3.0. Record source URL + commit + license in `THIRD_PARTY.md` before any vendoring (R-rule: GPL-3 compatible). Patches go to `patches/<project>/` per GEMINI.md.

**Open questions for a device/PC spike:**
- Does the labwc fork use `ASurfaceTransaction` with fences? (unknown, not in repo)
- Mali gralloc handle format for `AHardwareBuffer_createFromHandle` (tawc `wlegl.rs` avoids it on purpose).
- Does tawcroot's SIGSYS filter cover syscalls used by Mesa/PanVK in the guest?

## AHB import runtime (T178)

Device: SM-X910 tablet (Adreno, Android 16/API 36), adb shell user, no root. Binary `native/lodos-wl` bin `ahb-selftest` (feature `ahb-import`), run via `scripts/tablet-ahb-selftest.sh`.
Path: AHB 64x64 RGBA8 (CPU_WRITE_OFTEN|GPU_SAMPLED_IMAGE|GPU_COLOR_OUTPUT), CPU fill red, `import_ahb` (EGLImage -> GL_TEXTURE_EXTERNAL_OES), sampled into a 2D FBO via a fullscreen-triangle GLES3 program, `glReadPixels` center.
Result: `AHB_IMPORT_OK px=255,0,0,255` (T178 attempt 1). No app context needed: default EGL display + 1x1 pbuffer GLES3 worked from a plain shell binary.
