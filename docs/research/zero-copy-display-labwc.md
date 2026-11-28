# Zero-copy display path in labwc-android (T174)

Source: https://github.com/Xtr126/labwc-android @ `18eaeb78f36680d2a45d89815ae5a14b86d276d2` (shallow clone, `build/research/labwc-android`, ignored). License: GPL-2.0 (root `LICENSE`). Paths below are relative to that repo.

## TL;DR
- Buffers are allocated as **AHardwareBuffer** (AHB) by a wlroots allocator, then immediately converted to dmabuf attributes via the gralloc handle. The gralloc parsing is **minigbm-only** (`cros_gralloc_handle`).
- Presentation is `ASurfaceTransaction_setBuffer` per window (`ASurfaceControl` per `ANativeWindow`), one transaction per commit.
- **Fences are not implemented**: acquire fence is always `-1`, release callback is always `NULL`. No `sync_wait` definition exists.
- Resize and output-swapchain handling leak and drop buffers without waiting for release.
- On Mali, the allocator fails outright (dmabuf extraction is mandatory). The AHB presenter part is portable; the gralloc/dmabuf part is not.
- Verdict: **do not copy code** (GPL-2.0-only vs LodOS GPL-3). Reuse the design idea (AHB + ASurfaceControl transactions) and reimplement in `native/` (smithay).

## 1. Buffer allocation
- Allocator: `src/android/ahb_wlr_allocator.c:34-44`. `AHardwareBuffer_allocate` with usage `GPU_SAMPLED_IMAGE | COMPOSER_OVERLAY | GPU_FRAMEBUFFER`. `COMPOSER_OVERLAY` is what makes HWC direct scanout possible.
- Format: `drm_to_android_format` (`src/android/buffer_utils.cpp:31-50`). Only ABGR/XBGR map cleanly; ARGB/XRGB are mapped to the same Android formats with a "Colors are wrong" comment (`buffer_utils.cpp:36-45`).
- Dmabuf extraction is done at allocation time: `ahb_wlr_allocator.c:48-53`. If it fails, the allocation is released and returns NULL. This is a hard dependency on dmabuf export from the gralloc handle.
- Per-view buffers: `TinywlMainService.cpp:135-139` (format `AHB_FORMAT_PREFERRED_DRM`). Per-output swapchain (single slot): `src/android/android_output.c:56-94`, `slots[0]` at line 82-84.

## 2. Gralloc handle parsing
- Only `AHardwareBuffer_getDmabufAttributes` (`buffer_utils.cpp:75-106`) reads the handle. It casts `AHardwareBuffer_getNativeHandle()` straight to `struct cros_gralloc_handle` (`buffer_utils.cpp:83`). No magic, `numFds` or version check. `magic` is only logged (`cros_gralloc_util.cpp:39`).
- Layout: `src/android/cros_gralloc_handle.h:16-43` (minigbm `cros_gralloc_handle`, packed) and the `_alt` 32-bit usage variant at `:48-75`.
- Plane selection is a heuristic: `num_planes > DRV_MAX_PLANES(4)` switches to the `_alt` layout (`cros_gralloc_util.cpp:86-88`).
- A second handle path, `src/android/gralloc_handle.h` (110 lines, AOSP-style), is included but not used by the presenter path.
- Dead code: `ANativeWindow_sendWlrBuffer` (`buffer_utils.cpp:108-149`) has no callers and leaks the AHB it creates (never released).

## 3. Presentation (`ASurfaceTransaction_setBuffer`)
- Surface: `ASurfaceControl_createFromWindow` once per `ANativeWindow` (`src/android/buffer_presenter.cpp:66`).
- Per commit: `ASurfaceTransaction_create` → `ASurfaceTransaction_setBuffer(txn, sc, buf, fence)` at `buffer_presenter.cpp:144` → optional `setOnComplete` (`:152`) → `ASurfaceTransaction_apply` (`:160`) → delete (`:161`).
- Callers: view path `android_output.c:42-54` (renders the view into the AHB with `render_view_to_buffer`, then sends); output path `android_output.c:12-40` (renders scene into `slots[0]`, then sends); both from `output_commit` in `TinywlMainService.cpp:189-201`.
- The header claims `setBufferWithRelease` (API 36) is the intended path (`buffer_presenter.h:17-44`), but the call is commented out (`buffer_presenter.cpp:133-143`, TODO "ndk-sysroot r28"). Current code uses `setOnComplete`, which only reports "already released" (`on_complete_pre_api36`, `buffer_presenter.cpp:39-55`). It does not tell when SurfaceFlinger is done.
- Minor: `buffer_presenter_send_buffer` dereferences `manager` before its NULL check (`buffer_presenter.cpp:105`).

## 4. Fences (acquire/release)
- Acquire: every call site passes `-1` (`android_output.c:35`, `android_output.c:47`, `buffer_utils.cpp:149`). The render-to-AHB is `render_view_to_buffer` → `wlr_render_pass_submit` (`src/android/client_renderer.c:51-64`), which exports no fence. Correctness relies on the renderer finishing before the transaction is applied. Not verified here.
- Release: every call site passes `NULL` callback. The release-callback path is never exercised. Buffer reuse is not tracked.
- `sync_wait(int fd, int timeout)` is declared (`src/android/buffer_utils.h:23-24`) and has **no definition** anywhere in the repo (grep). Any future use will fail to link.
- Output swapchain has one slot (`android_output.c:82-84`). `output_commit` re-renders into `slots[0]` every commit (`android_output.c:34-35`) with no release wait. Tearing or overwrite of a buffer still being scanned out is likely under load (inference, not measured).

## 5. Resize
- View resize (`TinywlMainService.cpp:69-89`): `view_move_resize`, new AHB via `wlr_allocator_create_buffer`, then `wlr_buffer_drop` of the old AHB immediately (`:85`) with no release wait. New presenter at `:89` without destroying the old one (`onSurfaceChanged` at `:54` destroys first; the direct path does not).
- Output resize (`TinywlMainService.cpp:93-101`): `output->ahb_swapchain` is replaced at `:99` without freeing the old swapchain or its slot buffer (leak). New presenter at `:101` without destroying the old.
- Mismatch guard: `android_output.c:19-23` skips rendering when swapchain size != output size (so a resize stalls frames until the next commit).

## 6. Mali gralloc (R11)
- Allocator requires dmabuf extraction (`ahb_wlr_allocator.c:48`). R11 says Mali DMA_BUF export is broken (`getMemoryFd` returns fd=-1). So on Mali the allocator returns NULL and output swapchain creation fails (`android_output.c:86-89`). **This path cannot work on Mali as written.**
- The handle cast (`buffer_utils.cpp:83`) assumes minigbm layout. Mali gralloc handles are expected to differ (inference, not checked against a Mali header), and nothing validates the layout before the cast.
- Inference (not verified): the presenter part (AHB → `ASurfaceTransaction_setBuffer`, `buffer_presenter.cpp:100-161`) does not need dmabuf. A LodOS renderer that imports the AHB directly (EGL `eglGetNativeClientBufferANDROID` or Vulkan `VkImportAndroidHardwareBufferInfoANDROID`) would avoid the dmabuf step entirely on Mali. That is the reusable part.

## 7. Verdict per piece
| Piece | Reusable for LodOS? | Note |
|---|---|---|
| `buffer_presenter.cpp` (AHB → ASurfaceControl txn) | Design yes, code no | 160 lines, small. Reimplement in Rust (`ndk-sys`) or C shim in `native/`. Fix: fences, release callback, `setBufferWithRelease`. |
| `ahb_wlr_allocator.c` (AHB allocator) | Idea only | Tied to wlroots internals and minigbm dmabuf. Smithay has its own allocator model. |
| `cros_gralloc_*` (minigbm handle parsing) | No | minigbm-only. Mali is primary (R1). Also `cros_gralloc_*` is BSD-style; OK by itself. |
| `buffer_utils.cpp` format maps | Small reuse | Fix the ARGB/XRGB "wrong colors" mapping. |
| `TinywlMainService.cpp` surface lifecycle | No | JNI/AIDL glue, leaks on resize. |
| `client_renderer.c` | No | wlroots scene rendering into a buffer. |

## 8. License
- Root `LICENSE` is GPL-2.0 text. The "or any later version" wording (`LICENSE:244-245`) is GPL boilerplate, not a grant in the project's own sources. No SPDX or per-file grant found in `src/android`.
- Treat as **GPL-2.0-only**. GPL-2.0-only code cannot be combined into a GPL-3.0 work (FSF). Copying code into LodOS is not allowed without upstream relicensing.
- Ideas and interfaces (`ASurfaceTransaction`, AHB usage flags) are not copyrightable. Clean-room reimplementation from the public NDK docs is fine. Record that in THIRD_PARTY.md if any of this file's text is referenced.

## 9. Follow-up task candidates
1. **T-next (research, read-only):** how Mali/PanVK-kbase (T171 path) imports AHB into Vulkan/EGL without dmabuf. Output: `docs/research/mali-ahb-import.md`.
2. **T-next (impl, phone-gated):** LodOS `native/` AHB presenter with acquire/release fences, ≥2 slots, release-callback backpressure, `setBufferWithRelease` when API ≥36. Accept: grep the transaction log for non-`-1` fence, and check for no frame overwrite under load.
3. **T-next (decision, user):** the labwc-android code is GPL-2.0-only. Ask the user whether to clean-room reimplement (default) or ask upstream to relicense.
4. **T-next (diag, phone-gated):** measure buffer overwrite/tearing with the current single-slot output path to decide whether slot count must go to ≥3.

## Caveats
- Read-only. No build, no device. All "inference" items are marked.
- Line numbers match commit `18eaeb7`.
