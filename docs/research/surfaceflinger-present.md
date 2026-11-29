# SurfaceFlinger Direct Present (`ASurfaceTransaction`) vs EGL/GLES Compositing

## Summary

Once guest Vulkan frames arrive inside `lodos-wl` backed by `AHardwareBuffer` (AHB)
objects over the `AHB-WSI` socket (`native/lodos-wl/src/ahb_server.rs`), `lodos-wl`
faces a choice for the final display hop on Android:

1. **GLES compositing (current foundation):** Import each guest AHB as a
   `GL_TEXTURE_EXTERNAL_OES` via `eglGetNativeClientBufferANDROID` (`native/lodos-wl/src/ahb_import.rs`)
   and draw all Wayland toplevels, subsurfaces, cursors, and scaling passes into
   the app `SurfaceView` via `eglSwapBuffers`.
2. **Direct SurfaceFlinger presentation:** Attach the guest AHB straight to a
   SurfaceFlinger layer via `ASurfaceTransaction_setBuffer` (NDK API 29+), allowing
   Hardware Composer (HWC) to scan the buffer out in an overlay plane without
   a compositor GPU render pass.

**Recommendation:** Adopt a **staged hybrid**. Complete the GLES `ahb_import` path
first for desktop/multi-window/cursor correctness, then add an opt-in
`ASurfaceTransaction_setBuffer` **fullscreen direct-present ("game mode")** fast
path for a single opaque toplevel with no overlapping cursor/OSD layers.

## API facts

LodOS already targets `minSdk = 29`, `targetSdk = 35`, and `compileSdk = 36`
(`android/app/build.gradle.kts`), so all baseline NDK SurfaceControl APIs are
available natively without bumping minimum Android OS support:

- **Creation & hierarchy (API 29+):** [`ASurfaceControl_createFromWindow`](https://developer.android.com/ndk/reference/group/surface-control)
  (from `<android/surface_control.h>`) creates a child `ASurfaceControl` layer parented
  to the `SurfaceView` `ANativeWindow`, and `ASurfaceControl_create` attaches sub-layers.
  Note that on Android 15 (API 35), `wlroots-android-bridge` observed
  `ASurfaceControl_createFromWindow` returning `NULL` for some root window contexts
  (`docs/research/zero-copy-display.md`), whereas attaching a dedicated child
  `SurfaceView` or `SurfaceControl` via Java/Kotlin `SurfaceControl` (API 29+)
  avoids that quirk.
- **Buffer submission & acquire sync (API 29+):**
  `ASurfaceTransaction_setBuffer(txn, control, ahb, acquire_fence_fd)` hands an AHB
  plus an optional `SYNC_FD` acquire fence to SurfaceFlinger. Ownership of
  `acquire_fence_fd` transfers to SurfaceFlinger (`-1` means already signaled).
  The AHB should carry `AHARDWAREBUFFER_USAGE_GPU_SAMPLED_IMAGE | AHARDWAREBUFFER_USAGE_GPU_FRAMEBUFFER | AHARDWAREBUFFER_USAGE_COMPOSER_OVERLAY`
  so HWC can promote it to a display overlay without an extra GPU blit (`docs/research/ahb-dmabuf.md`).
- **Release fences & API 29–35 vs API 36:**
  - **API 29–35:** Caller registers `ASurfaceTransaction_setOnComplete(txn, ctx, cb)`
    and reads `ASurfaceTransactionStats_getPreviousReleaseFenceFd(stats, control)`.
    Because the callback returns the release fence for the *previous* buffer after
    the next frame is latched, triple buffering (`>= 3` slots, matching `DEFAULT_MAX_SLOTS = 3`
    in `native/lodos-wl/src/ahb_pool.rs`) is mandatory to avoid stalling or overwriting
    a buffer still scanned out by HWC. The caller owns the returned `release_fence_fd`
    and must close it cleanly.
  - **API 31+ extras:** `ASurfaceTransaction_setOnCommit` notifies earlier latch
    points; `ASurfaceTransaction_setBufferTransform` and `ASurfaceTransaction_setCrop` /
    `ASurfaceTransaction_setPosition` replace legacy API 29 `setGeometry`;
    `ASurfaceTransaction_setEnableBackPressure` avoids queueing dropped intermediate frames.
  - **API 36+ (`ASurfaceTransaction_setBufferWithRelease`):** Per [`surface_control.h`](https://android.googlesource.com/platform/frameworks/native/+/refs/heads/main/include/android/surface_control.h),
    API 36 introduces per-buffer release callbacks directly on submission, letting
    runtime checks (`__builtin_available(android 36, *)` / `dlsym`) tighten buffer reuse
    further on Android 16+ while keeping the `setOnComplete` path for API 29–35.

## How others use it

1. **Chromium & Android WebView (`GLSurfaceEGLSurfaceControl`):**
   In Chromium's [`gl_surface_egl_surface_control.cc`](https://chromium.googlesource.com/chromium/src/+/main/ui/gl/gl_surface_egl_surface_control.cc),
   the Viz display compositor allocates AHB-backed `SurfaceControl` child layers to
   promote video and full-bleed canvas overlays directly to HWC. Scroll and crop
   updates happen atomically inside one `ASurfaceTransaction`, while previous release
   fences returned through `OnComplete` flow back to GPU command buffers before slot reuse.
   Fallback to GL composition remains active whenever blending, clipped damage, or
   unsupported color spaces prevent overlay promotion.
2. **wlroots-android-bridge / labwc-android (`docs/research/zero-copy-display-labwc.md`):**
   Uses one `ASurfaceControl` per window (via per-toplevel `AndroidExternalSurface`
   in `SurfaceViewActivity`) and calls `ASurfaceTransaction_setBuffer` per commit.
   However, our source review (`docs/research/zero-copy-display-labwc.md`) exposed
   critical gaps: `labwc-android` passes `-1` for acquire fences, `NULL` for release
   callbacks, and only 1 output slot (`slots[0]`), causing resize leaks and potential
   tearing, and it fails outright on Mali due to minigbm handle assumptions.
   Its GPL-2.0-only license also forbids copying code; LodOS must clean-room
   implement from NDK headers.
3. **tawc (`docs/research/zero-copy-display.md`):**
   Uses Smithay 0.7 (same compositor base as `native/lodos-wl`) + `gl_import.rs`
   to turn AHB handles into GLES external textures and composite everything into
   the SurfaceView (`eglSwapBuffers`), guaranteeing uniform multi-window, cursor,
   and scaling behavior first before optimizing overlays.

## Comparison

| Dimension | GLES Compose in `lodos-wl` (`ahb_import.rs` + `SurfaceView`) | Direct `ASurfaceTransaction_setBuffer` (HWC Overlay) |
|---|---|---|
| **Latency (frames)** | +1 compositor GPU pass (~1–3 ms GPU work + queued `ANativeWindow` swap) | **Lowest** (-1 GPU render pass; 0 compositor blit when HWC promotes to overlay) |
| **Power / memory bandwidth** | Extra full-screen RGBA8 read + write on every guest frame (~3.7 MB R+W per 720p frame @ 60 Hz = ~440 MB/s+) | **Zero compositor bandwidth** in true HWC overlay; falls back to SF GPU compose if overlay planes exhausted |
| **CPU / GPU cost** | Minimal CPU; steady fragment-shader cost in `lodos-wl` EGL context | Near-zero GPU cost in `lodos-wl`; small JNI/NDK transaction cost |
| **Multi-window (Phosh)** | **Trivial**: one EGL render pass handles Z-order, rounded corners, CSD shadows, panel | Complex: needs N child `ASurfaceControl`s + Z-order sync; Android HWC has limited hardware overlay planes (often 4–6) |
| **Cursor rendering** | Composite `wl_pointer` cursor sprite cleanly anywhere | Needs either a separate overlay `ASurfaceControl` plane or guest-baked cursor |
| **Scaling & rotation** | Arbitrary GL viewport / aspect / letterbox / integer scaling | `setGeometry` / `setBufferTransform` / `setCrop`; fractional scaling triggers SF GPU fallback |
| **Protected / YUV / HDR** | Standard RGBA8 OES texture; HDR tone-mapping easy in shader | Needs explicit `setBufferDataSpace` (`ADataSpace`); wrong `alpha`/`premul` transparency causes black halo |
| **Mali / Adreno failure modes** | Uniform GLES `EGL_ANDROID_image_native_buffer` (`ahb-dmabuf.md` confirmed zero-copy lockback on Mali) | Vendor HWC glitches if buffer lacks `COMPOSER_OVERLAY` usage or uses non-displayable AFBC/UBWC tiling (`SurfaceFlinger` rejects or falls back to black frame) |

## Recommendation

**Keep GLES composition (`native/lodos-wl/src/ahb_import.rs`) as the primary backend,
and add an `ASurfaceTransaction_setBuffer` fast path strictly for fullscreen single-toplevel
"game mode".**

Rationale for LodOS targets (Phosh desktop + games such as Hades):

- **Phosh desktop sessions** (`docs/research/zero-copy-display.md`) involve panels,
  popups, software cursors, and resizing dialogs, where GLES composition avoids HWC
  plane exhaustion, resize races, and multi-layer Z-order bugs.
- **Fullscreen games** render a single opaque toplevel filling the entire SurfaceView
  with fixed dimensions and optional letterbox geometry. Bypassing `lodos-wl`'s GLES
  pass with `ASurfaceTransaction_setBuffer` saves one GPU submit + memory round-trip
  per frame, reduces frame-to-photon latency, and lowers SoC thermal load.
- Safety valve: if `ASurfaceControl_createFromWindow` returns `NULL`, if cursor visibility
  is active and no overlay cursor layer is available, or if multiple visible toplevels/subsurfaces
  exist, `lodos-wl` seamlessly routes the frame through `ahb_import.rs` GLES compositing
  without restarting the guest session.

## Plan

1. **Phase 1 — GLES AHB composition baseline (T220):** Finish wiring guest
   `ahb_wsi_client.c` -> host `ahb_server.rs` -> `ahb_import.rs` (`GL_TEXTURE_EXTERNAL_OES`)
   with `SYNC_FD` acquire/release fences. Measure baseline frame pacing via
   `tools/frame-stats.py`.
2. **Phase 2 — `ASurfaceControl` presenter wrapper (clean-room NDK C/Rust shim):**
   - Wrap a child `ASurfaceControl` attached to the `SurfaceView` `ANativeWindow`
     (falling back cleanly if `NULL`).
   - Implement `PresentSink` backend using `ASurfaceTransaction_create`,
     `ASurfaceTransaction_setBuffer` (passing non-`-1` `acquire_fence`),
     `ASurfaceTransaction_setBufferTransparency(OPAQUE)`, and `ASurfaceTransaction_setOnComplete`
     to capture `ASurfaceTransactionStats_getPreviousReleaseFenceFd` back into
     `ahb_server.rs` `OP_RELEASE` (with `setBufferWithRelease` runtime upgrade on API 36+).
3. **Phase 3 — Game-mode eligibility gate & toggle:**
   Enable direct present automatically when: mapped toplevel count == 1, no visible
   popup/subsurface, opaque surface matching output aspect, and no active uncomposited cursor.
   Expose an env/ctl override (`LODOS_SF_DIRECT=0|1|auto`) for A/B benchmarking via
   `tools/frame-stats.py --compare`.
4. **Phase 4 — On-device validation:** Verify on POCO X7 Pro (Mali-G720) and Tab S9 Ultra
   (Adreno 740) with `dumpsys SurfaceFlinger` / `dumpsys gfxinfo` confirming `HWC` Device
   composition (`Device` vs `Client`) and zero frame tears or release-fence leaks.

## References

1. [Android NDK SurfaceControl API Reference](https://developer.android.com/ndk/reference/group/surface-control)
2. [Android AOSP `surface_control.h`](https://android.googlesource.com/platform/frameworks/native/+/refs/heads/main/include/android/surface_control.h)
3. [Android NDK `AHardwareBuffer` Usage Flags](https://developer.android.com/ndk/reference/group/a-hardware-buffer)
4. [Android Graphics Sync Fences (`SurfaceFlinger` & `HWC`)](https://source.android.com/docs/core/graphics/sync)
5. [Android SurfaceFlinger Architecture](https://source.android.com/docs/core/graphics/surfaceflinger-windowmanager)
6. [Chromium `gl_surface_egl_surface_control.cc`](https://chromium.googlesource.com/chromium/src/+/main/ui/gl/gl_surface_egl_surface_control.cc)
7. [Android IssueTracker 320706287 (`ASurfaceControl_createFromWindow` behavior)](https://issuetracker.google.com/issues/320706287)
8. [Xtr126/labwc-android (design context only; GPL-2.0-only)](https://github.com/Xtr126/labwc-android)
9. [Xtr126/wlroots-android-bridge](https://github.com/Xtr126/wlroots-android-bridge)
10. [wmww/tawc (`gl_import.rs` reference)](https://github.com/wmww/tawc)
11. Local context: `docs/research/zero-copy-display.md`, `docs/research/zero-copy-display-labwc.md`, `docs/research/ahb-dmabuf.md`, `native/lodos-wl/src/ahb_import.rs`, `native/lodos-wl/src/ahb_server.rs`, `native/lodos-wl/src/ahb_pool.rs`, `android/app/build.gradle.kts`, `tools/frame-stats.py`.
