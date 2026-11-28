# Zero-Copy Guest WSI to `lodos-wl` AHardwareBuffer Display Design (T220)

## Goal

Eliminate CPU frame readbacks and `wl_shm` memory copies on the LodOS display path (currently capped around ~40–50 FPS per `docs/research/zero-copy-display.md`) by rendering guest Vulkan/Zink frames directly into GPU-shareable **`AHardwareBuffer` (AHB)** memory and compositing them in `native/lodos-wl/src/ahb_import.rs` (`EGLImage` -> `GL_TEXTURE_EXTERNAL_OES`, already verified on Android in `T178`: `AHB_IMPORT_OK px=255,0,0,255`).

Design constraints derived from repo measurements:
- Must work **rootless** at Android app UID (`org.lodos.app`) on both **Mali-G720 (PanVK-kbase / `/dev/mali0`)** and **Adreno 740 (Turnip / `/dev/kgsl-3d0`)**, plus the `vk-bridge` fallback.
- Must work for **glibc** guest processes inside `proot` (`android/app/src/main/java/org/lodos/app/guest/GuestLaunch.kt`), where Android Bionic `libandroid.so` and `ugralloc` are absent.
- Must never depend on `vkGetMemoryFdKHR(DMA_BUF)` export from Mali Vulkan (broken on Mali vendor driver, returns `fd=-1`, `docs/research/ahb-dmabuf.md`) or `kbase` dma-buf export (absent in PanVK-kbase ports, `docs/research/mali-ahb-import.md`), nor on minigbm-only `cros_gralloc_handle` parsing (`docs/research/zero-copy-display-labwc.md`).
- Must preserve clean, automatic fallback to `wl_shm` when zero-copy negotiation fails.

---

## Current path

Today, every presented frame crosses two CPU copies and a synchronous GPU stall:

```
+-------------------------------------------------------------------------+
| proot Debian arm64 Guest (glibc)                                        |
|  [App / Zink / phoc]                                                    |
|     |  Render into VkImage (OPTIMAL, device-local)                      |
|     v                                                                   |
|  [WSI: native/vk-bridge/icd/wsi_wayland.c OR wlroots SHM readback]      |
|     |  1. GPU copy VkImage -> host-visible readback buffer              |
|     |  2. vkWaitForFences()  <-- synchronous CPU stall                  |
|     |  3. memcpy() into wl_shm memfd  <-- Copy #1 (CPU)                 |
|     |  4. wl_surface.attach(wl_shm_buf) + damage + commit               |
+-----+-------------------------------------------------------------------+
      |  AF_UNIX (<filesDir>/display/wayland-0)
      v
+-------------------------------------------------------------------------+
| Android Host Process (org.lodos.app)                                    |
|  [native/lodos-wl/src/lib.rs (Smithay)]                                 |
|     |  5. with_buffer_contents() reads wl_shm bytes                     |
|     |  6. ANativeWindow_lock() + row memcpy()  <-- Copy #2 (CPU)        |
|     |  7. ANativeWindow_unlockAndPost()                                 |
+-----+-------------------------------------------------------------------+
      v
  [DisplayActivity SurfaceView / SurfaceFlinger]
```

Key evidence in the current codebase:
- `native/vk-bridge/icd/wsi_wayland.c`: implements guest-side WSI (`VK_KHR_surface`, `VK_KHR_wayland_surface`, `VK_KHR_swapchain`) using a readback buffer + `vkWaitForFences` + `memcpy` to `wl_shm`.
- `patches/wlroots/0001-lodos-nodrm-gles2-shm-readback.patch`: nested `phoc` renders into a GLES FBO and calls `glReadPixels` into a `wl_shm` buffer when `/dev/dri` is absent.
- `native/lodos-wl/src/lib.rs`: `DmabufHandler::dmabuf_imported` (`L857`) currently calls `notifier.failed()`, leaving only `wl_shm` active; Android presentation uses `ANativeWindow_lock` + CPU copy.
- `native/lodos-wl/src/ahb_import.rs`: already implements `import_ahb()` (`eglGetNativeClientBufferANDROID` -> `eglCreateImageKHR` -> `glEGLImageTargetTexture2DOES`) and passed `T178` on SM-X910 (`scripts/tablet-ahb-selftest.sh`).

---

## Options

Three candidate architectures were evaluated against hardware probes (`docs/research/ahb-dmabuf.md`, `docs/research/mali-ahb-import.md`, `docs/research/zero-copy-display.md`) and upstream Mesa / Wayland / Android sources:

### Option A: Guest allocates & exports dma-buf via `VK_EXT_external_memory_dma_buf` + `zwp_linux_dmabuf_v1`; host wraps into AHB or imports dma-buf via EGL

- **Upstream references**:
  - Wayland [`linux-dmabuf-v1`](https://wayland.app/protocols/linux-dmabuf-unstable-v1) protocol
  - Khronos [`VK_EXT_external_memory_dma_buf`](https://registry.khronos.org/vulkan/specs/latest/man/html/VK_EXT_external_memory_dma_buf.html)
  - Mesa PanVK memory export ([`panvk_device_memory.c`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_device_memory.c#L76-L124))
- **Why it fails on LodOS Mali**:
  1. On Mali-G720 vendor Vulkan (`docs/research/ahb-dmabuf.md`), `vkGetMemoryFdKHR(DMA_BUF)` returns `fd=-1` (import-only).
  2. On PanVK-kbase (`docs/research/mali-ahb-import.md`, option A3), kbase BOs have no working `dma-buf` export ioctl in `zenithblue`/`JimVulkan` builds.
  3. On Android host, there is **no public NDK API** to wrap an arbitrary bare `dma-buf` fd into an `AHardwareBuffer`. Reconstructing a `native_handle_t` for `AHardwareBuffer_createFromHandle` is vendor-specific and breaks on Mali (documented in `docs/research/zero-copy-display-labwc.md` for Xtr126/labwc-android and in [wmww/tawc `wlegl.rs`](https://github.com/wmww/tawc/blob/main/compositor/src/wlegl.rs)).

### Option B: Host allocates AHB, sends AHB to guest; glibc guest imports via `VK_ANDROID_external_memory_android_hardware_buffer`

- **Upstream references**:
  - Khronos [`VK_ANDROID_external_memory_android_hardware_buffer`](https://registry.khronos.org/vulkan/specs/latest/man/html/VK_ANDROID_external_memory_android_hardware_buffer.html)
  - Mesa PanVK Android guard ([`panvk_vX_physical_device.c#L42,L240`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L42)) and [`panvk_android.c`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_android.c#L19-L80)
  - Android NDK [`AHardwareBuffer`](https://developer.android.com/ndk/reference/group/a-hardware-buffer)
- **Why it fails in glibc guests**:
  - In Mesa PanVK (`panvk_vX_physical_device.c#L42`), `VK_ANDROID_external_memory_android_hardware_buffer` is gated on `bool has_gralloc = vk_android_get_ugralloc() != NULL;`.
  - A **glibc** guest inside `proot` has no Bionic `libandroid.so` / `ugralloc` (`has_gralloc == false`), so `VK_ANDROID_external_memory_android_hardware_buffer` is **unavailable** in glibc PanVK and glibc Turnip.
  - Even on Bionic `vk-bridge`, sending an AHB handle via `AHardwareBuffer_sendHandleToUnixSocket` only works between two Android Bionic processes, not into glibc.

### Option C (Selected): Host-Allocated AHB + Host-Extracted `dma-buf` fd -> Guest `VK_EXT_external_memory_dma_buf` Import

- **How it works**:
  1. **Host (`lodos-wl`) allocates the `AHardwareBuffer`** via `AHardwareBuffer_allocate` (always allowed at Android app UID, `docs/research/ahb-dmabuf.md`) and keeps ownership of the `AHardwareBuffer*` in a per-client slot table keyed by `slot_id`.
  2. **Host extracts the underlying `dma-buf` fd** from `AHardwareBuffer_getNativeHandle(ahb)` using safe fd probing (never hardcoding `data[0]`: on Mali/MediaTek MT6899, `data[0]` is `anon_inode:gralloc_extra` while `data[1]` is the `mtk_mm-uncached` `dmabuf` fd, per `docs/research/ahb-dmabuf.md` and `docs/research/mali-ahb-import.md`).
  3. **Host sends `(slot_id, width, height, stride_bytes, drm_fourcc, modifier)` + `dmabuf_fd`** to the guest over an `AF_UNIX` `SOCK_SEQPACKET` (or custom Wayland protocol) via `SCM_RIGHTS`.
  4. **Guest (glibc PanVK, glibc Turnip, or `vk-bridge`) imports `dmabuf_fd`** using standard Linux **`VK_EXT_external_memory_dma_buf`** (`VkImportMemoryFdInfoKHR` + `VkImageDrmFormatModifierExplicitCreateInfoEXT`). Note that `DMA_BUF` **import** works on PanVK (`pan_kmod_bo_import` / `KBASE_IOCTL_MEM_IMPORT`), Turnip (`KGSL_IOCTL_GPUOBJ_IMPORT`), Mali vendor Vulkan (`docs/research/ahb-dmabuf.md`), and Linux PC Vulkan drivers!
  5. **Guest renders directly into the imported `VkImage`** and exports an **explicit `SYNC_FD`** via `VK_KHR_external_fence_fd` / `VK_KHR_external_semaphore_fd` (`VK_EXTERNAL_FENCE_HANDLE_TYPE_SYNC_FD_BIT`).
  6. **Guest presents `(slot_id, acquire_sync_fd)`** to `lodos-wl`.
  7. **`lodos-wl` looks up its own `AHardwareBuffer*` by `slot_id`** (zero gralloc handle reconstruction!), waits GPU-side on `acquire_sync_fd` via [`EGL_ANDROID_native_fence_sync`](https://registry.khronos.org/EGL/extensions/ANDROID/EGL_ANDROID_native_fence_sync.txt) (`eglCreateSyncKHR` + `eglWaitSyncKHR`), imports the cached `AHardwareBuffer*` via `native/lodos-wl/src/ahb_import.rs` (`import_ahb` -> `GL_TEXTURE_EXTERNAL_OES`, ported from [wmww/tawc `gl_import.rs`](https://github.com/wmww/tawc/blob/main/compositor/src/gl_import.rs)), composites to the EGL window surface (`SurfaceView`) or future `ASurfaceTransaction_setBuffer`, and sends a **release `sync_fd`** (`eglDupNativeFenceFDANDROID`) back to the guest.

### Comparison matrix

| Criterion | Option A (Guest dmabuf export) | Option B (Guest AHB ext) | Option C (Host AHB -> Guest dmabuf import) |
| :--- | :--- | :--- | :--- |
| Works in glibc `proot` guest? | No on Mali/kbase (no export) | No (`has_gralloc == false`) | **Yes** (standard `VK_EXT_external_memory_dma_buf` import) |
| Works on Mali-G720 (PanVK & blob)? | No (`fd=-1` / no kbase export) | Only Bionic host, not glibc | **Yes** (`DMA_BUF` import proven; kbase cross-proc probe in task 2) |
| Works on Adreno 740 (Turnip KGSL)? | Partial (host still lacks AHB) | No in glibc | **Yes** (Turnip imports dmabuf; host owns AHB) |
| Avoids vendor gralloc handle parsing? | No (`cros_gralloc` fails on Mali) | Yes | **Yes** (host only reads fd from its own AHB) |
| Explicit acquire/release sync fences? | Yes | Yes | **Yes** (`SYNC_FD` both directions) |
| Testable on Linux PC? | Yes | No | **Yes** (host allocates `memfd`/GBM dmabuf on PC) |

---

## Decision

Adopt **Option C (Host-Allocated AHB + Guest `VK_EXT_external_memory_dma_buf` Import)** as the zero-copy display architecture for LodOS:
- **Allocator ownership**: Always host-side (`lodos-wl` via `AHardwareBuffer_allocate` on Android; `dma_heap` / `memfd` / GBM dmabuf in PC test mode).
- **Buffer ring size**: **3 slots (triple-buffered)** per swapchain/surface so GPU rendering, compositor sampling, and SurfaceFlinger scanout never contend or overwrite an in-flight buffer (avoiding the single-slot tearing bug noted in `docs/research/zero-copy-display-labwc.md`).
- **Sync model**: Explicit `SYNC_FD` fences in both directions (`acquire_fd` guest -> host; `release_fd` host -> guest). Never rely on `vkQueueWaitIdle` or `glFinish` on the hot path.
- **`vk-bridge` fast path**: When running via `native/vk-bridge/server/vkb_server.c` (Bionic host), the host server can import the same `dmabuf_fd` via `VK_EXT_external_memory_dma_buf` (proven on Mali blob in `docs/research/ahb-dmabuf.md`) so both direct-ICD (`PanVK`/`Turnip`) and `vk-bridge` share one protocol.

---

## Protocol

A lightweight, versioned **sideband `AF_UNIX` `SOCK_SEQPACKET` channel** (`<filesDir>/display/ahb-wsi.sock`, bound into the guest at `/run/lodos-host/ahb-wsi.sock`) OR a minimal private Wayland extension (`zwp_lodos_ahb_pool_v1`) carries allocation and present messages alongside standard Wayland (`xdg_shell` / `wl_surface`). Using a dedicated `SOCK_SEQPACKET` channel (matching `native/vk-bridge/transport/sock.h` `SCM_RIGHTS` framing) keeps `lodos-wl` free of custom `wayland-scanner` XML dependencies in Phase 1 while binding cleanly to a `wl_surface` via a 64-bit `surface_token` (or attaching a dummy/zero-copy `wl_buffer` backed by `slot_id` inside `lodos-wl`).

### Message framing (little-endian 56-byte fixed header + optional `SCM_RIGHTS` fd)

```c
struct lodos_ahb_msg {
    uint32_t magic;        /* 'LAHB' = 0x4248414C (offset 0) */
    uint16_t version;      /* 1 (offset 4) */
    uint16_t opcode;       /* enum lodos_ahb_op (offset 6) */
    uint32_t req_id;       /* echoed in reply (offset 8) */
    uint32_t surface_id;   /* Wayland wl_surface object id or client token (offset 12) */
    uint32_t slot_id;      /* 0..7 host-assigned buffer slot (offset 16) */
    uint32_t width;        /* pixels (offset 20) */
    uint32_t height;       /* pixels (offset 24) */
    uint32_t stride_bytes; /* row pitch in bytes (from AHardwareBuffer_describe, offset 28) */
    uint32_t drm_fourcc;   /* DRM_FORMAT_ABGR8888 (0x34324241) or XBGR8888 (offset 32) */
    uint32_t reserved;     /* 0; explicit alignment pad before drm_modifier (offset 36) */
    uint64_t drm_modifier; /* DRM_FORMAT_MOD_LINEAR (0) initially (offset 40) */
    int32_t  status;       /* 0 = OK, negative errno on error (offset 48) */
    uint32_t flags;        /* bit 0: has_fd, bit 1: y_inverted (offset 52; total = 56B) */
};
```

### Opcodes and fd passing (`SCM_RIGHTS`)

| Opcode | Direction | Ancillary fd (`SCM_RIGHTS`) | Purpose |
| :--- | :--- | :--- | :--- |
| `OP_HELLO` (1) | Guest -> Host | none | Negotiate protocol version, supported formats/modifiers, and `max_slots` (3). |
| `OP_ALLOC_SLOT` (2) | Guest -> Host | none | Request host to allocate an AHB of `(width, height, drm_fourcc, drm_modifier)` for `surface_id`. |
| `OP_ALLOC_REPLY` (3) | Host -> Guest | `dmabuf_fd` (1 fd) | Returns `slot_id`, actual `stride_bytes`, `drm_modifier`, and dup'd `dmabuf_fd` (host retains `AHardwareBuffer*`). |
| `OP_PRESENT` (4) | Guest -> Host | optional `acquire_sync_fd` (0 or 1 fd) | Signals `slot_id` is ready for composition; `flags & 1` indicates `acquire_sync_fd` attached. |
| `OP_RELEASE` (5) | Host -> Guest | optional `release_sync_fd` (0 or 1 fd) | Host finished sampling `slot_id`; guest waits on `release_sync_fd` before re-rendering into `slot_id`. |
| `OP_FREE_SLOT` (6) | Guest -> Host | none | Destroys `slot_id` on swapchain resize/teardown; host waits/releases `AHardwareBuffer` and cached `GlTexture`. |

### Formats and DRM modifiers
- **Primary format**: `AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM` (`1`) <-> `DRM_FORMAT_ABGR8888` (`0x34324241`) <-> `VK_FORMAT_R8G8B8A8_UNORM` (`37`). Avoid `BGRA8` initially because `docs/research/ahb-dmabuf.md` observed swizzle ambiguity on Mali (`externalFormat 0x28`).
- **Secondary opaque format**: `AHARDWAREBUFFER_FORMAT_R8G8B8X8_UNORM` (`2`) <-> `DRM_FORMAT_XBGR8888` (`0x34324258`).
- **Modifier negotiation**:
  - Phase 1 uses **`DRM_FORMAT_MOD_LINEAR` (`0x0`)** exclusively: host allocates with `AHARDWAREBUFFER_USAGE_GPU_SAMPLED_IMAGE | AHARDWAREBUFFER_USAGE_GPU_COLOR_OUTPUT | AHARDWAREBUFFER_USAGE_CPU_WRITE_OFTEN` (or `LINEAR` hint) so stride is deterministic (`stride_px * 4`) and both PanVK/Turnip and Mali blob can import with `VkImageDrmFormatModifierExplicitCreateInfoEXT` (`planeCount = 1`, `offset = 0`, `rowPitch = stride_bytes`).
  - Phase 2 (optimization) can advertise `DRM_FORMAT_MOD_ARM_AFBC(...)` on Mali or `DRM_FORMAT_MOD_QCOM_COMPRESSED` on Adreno once gralloc metadata modifier queries are verified on device.

### Host `dmabuf` fd extraction rule (Mali-safe)
Never assume `native_handle_t->data[0]` is the `dma-buf` fd (`docs/research/ahb-dmabuf.md` proved `data[0]` is `gralloc_extra` and `data[1]` is `mtk_mm-uncached` on Mali-G720). Host iterates `i = 0 .. handle->numFds - 1`:
1. Inspect `/proc/self/fd/<fd>` via `readlink`: match `dmabuf` (or `anon_inode:dmabuf`), AND
2. Verify `lseek(fd, 0, SEEK_END) >= (off_t)stride_bytes * height` (restoring offset `0`), AND
3. Optionally verify `ioctl(fd, DMA_BUF_IOCTL_SYNC, &sync)` succeeds (`errno != ENOTTY`).
4. Duplicate the matched fd with `fcntl(fd, F_DUPFD_CLOEXEC, 0)` before sending via `SCM_RIGHTS` and close the dup immediately after `sendmsg`.

### Synchronization (fences)
- **Guest -> Host (`acquire_sync_fd`)**: Guest submits rendering work signaling a `VkFence` / `VkSemaphore` created with `VK_EXTERNAL_FENCE_HANDLE_TYPE_SYNC_FD_BIT` (`VK_KHR_external_fence_fd`), exports `acquire_sync_fd` via `vkGetFenceFdKHR`, sends it with `OP_PRESENT`, and closes its local copy.
- **Host GPU wait**: `lodos-wl` imports `acquire_sync_fd` into EGL via `eglCreateSyncKHR(dpy, EGL_SYNC_NATIVE_FENCE_ANDROID, {EGL_SYNC_NATIVE_FENCE_FD_ANDROID, fd, EGL_NONE})` (transfers fd ownership to EGL on success!) and calls `eglWaitSyncKHR(dpy, sync, 0)` before drawing the `GL_TEXTURE_EXTERNAL_OES` quad. No CPU `sync_wait` needed on the render thread.
- **Host -> Guest (`release_sync_fd`)**: After `eglSwapBuffers` (or `ASurfaceTransaction_apply`), `lodos-wl` creates an EGL native fence sync, flushes GL, calls `eglDupNativeFenceFDANDROID(dpy, sync)` to get `release_sync_fd`, sends `OP_RELEASE(slot_id, release_sync_fd)`, and destroys the EGL sync.
- **Guest reuse wait**: On `vkAcquireNextImageKHR`, the guest imports `release_sync_fd` into the swapchain acquire semaphore via `vkImportSemaphoreFdKHR` (`VK_SEMAPHORE_IMPORT_TEMPORARY_BIT`, `SYNC_FD`) or waits with `poll(fd, POLLIN)` if the driver lacks semaphore sync-fd import.

---

## Guest side changes

1. **`native/vk-bridge/icd/wsi_wayland.c`** (guest WSI for `vk-bridge` and reusable as a standalone guest WSI layer):
   - Add an `ahb_wsi_client` helper connecting to `$LODOS_AHB_WSI_SOCK` (default `/run/lodos-host/ahb-wsi.sock`) using `native/vk-bridge/transport/sock.c` (`SCM_RIGHTS` send/recv helpers).
   - In `icd_vkCreateSwapchainKHR`: send `OP_HELLO`; if host supports zero-copy, request `imageCount` (3) slots via `OP_ALLOC_SLOT`, receive `dmabuf_fd` + `stride_bytes`, create each swapchain `VkImage` with `VkExternalMemoryImageCreateInfo(DMA_BUF_BIT_EXT)` + `VkImageDrmFormatModifierExplicitCreateInfoEXT(LINEAR, rowPitch=stride_bytes)`, and bind memory imported via `VkImportMemoryFdInfoKHR(DMA_BUF_BIT_EXT)`.
   - In `icd_vkAcquireNextImageKHR`: select a free slot not owned by host; if `release_sync_fd >= 0`, import into the caller's semaphore/fence via `vkImportSemaphoreFdKHR` / `vkImportFenceFdKHR`.
   - In `icd_vkQueuePresentKHR`: submit a signal-fence/semaphore exported as `acquire_sync_fd` (`vkGetFenceFdKHR`), send `OP_PRESENT(slot_id, acquire_sync_fd)` instead of readback + `wl_shm` `memcpy`.
   - In `icd_vkDestroySwapchainKHR`: send `OP_FREE_SLOT` for all slots and destroy imported `VkImage`/`VkDeviceMemory`.
2. **Direct-ICD guest path (PanVK / Turnip + Zink + `phoc`)**:
   - Build PanVK (`scripts/build-panvk-jim-glibc.sh`) and Turnip (`scripts/build-turnip-glibc.sh`) with `-Dplatforms=wayland` so Mesa WSI is available, OR place a lightweight Vulkan WSI layer (sharing the `ahb_wsi_client` code from `native/vk-bridge/icd/wsi_wayland.c`) in `VK_INSTANCE_LAYERS` that intercepts `VK_KHR_swapchain` on `lodos-wl` surfaces without modifying upstream Mesa.
   - For nested `phoc` (`patches/wlroots/0001-lodos-nodrm-gles2-shm-readback.patch`), add a `LODOS_WLR_AHB=1` render-target backend that requests 3 host AHB slots and imports their `dmabuf_fd` into Zink/EGL via `eglCreateImageKHR(EGL_LINUX_DMA_BUF_EXT)` instead of `glReadPixels` -> `wl_shm`.
3. **Android guest launcher (`android/app/src/main/java/org/lodos/app/session/DesktopLaunchPlan.kt`, `android/app/src/main/java/org/lodos/app/guest/GuestLaunch.kt`)**:
   - Bind `<filesDir>/display/ahb-wsi.sock` to `/run/lodos-host/ahb-wsi.sock` and export `LODOS_AHB_WSI_SOCK=/run/lodos-host/ahb-wsi.sock`.

---

## Host side changes

All host changes live in `native/lodos-wl/`:

1. **New module `ahb_pool.rs` under `native/lodos-wl/src/`** (gated behind `#[cfg(feature = "ahb-import")]` + PC mock backend):
   - `AhbSlot`: owns `*mut AHardwareBuffer`, cached `Option<GlTexture>` (from `native/lodos-wl/src/ahb_import.rs`), `width`, `height`, `stride_bytes`, `drm_fourcc`, `in_use_by_host: bool`.
   - `alloc_slot(...)`: calls `AHardwareBuffer_allocate` + `AHardwareBuffer_describe` + `AHardwareBuffer_getNativeHandle`, runs the safe `dmabuf` fd finder (`/proc/self/fd` + `lseek` + `DMA_BUF_IOCTL_SYNC`), and returns `(slot_id, stride_bytes, OwnedFd)`.
   - `free_slot(slot_id)`: calls `ahb_import::destroy_texture()` (on EGL thread) then `AHardwareBuffer_release()`.
2. **New module `ahb_proto.rs` under `native/lodos-wl/src/`**:
   - Registers the `SOCK_SEQPACKET` listener (`ahb-wsi.sock`) in `lodos-wl`'s `calloop` event loop (`native/lodos-wl/src/lib.rs`).
   - Dispatches `OP_HELLO`, `OP_ALLOC_SLOT`, `OP_PRESENT`, `OP_FREE_SLOT`; handles `SCM_RIGHTS` fd receipt/transmission and client disconnect cleanup (freeing all slots owned by a disconnected client).
3. **GLES2/3 presenter in `native/lodos-wl/src/lib.rs` (replacing CPU `ANativeWindow_lock` when AHB is active)**:
   - On `surfaceCreated` / `surfaceChanged` (`android/app/src/main/java/org/lodos/app/DisplayActivity.kt`), create an `EGLSurface` from `ANativeWindow` (`eglCreateWindowSurface`) with a single GLES3 context on the render thread.
   - On `OP_PRESENT(slot_id, acquire_fd)`:
     - Import `acquire_fd` via `eglCreateSyncKHR(EGL_SYNC_NATIVE_FENCE_ANDROID)` + `eglWaitSyncKHR`.
     - Lazily call `ahb_import::import_ahb(egl_dpy, slot.ahb, w, h, fmt)` once per `slot_id` and cache the `GlTexture`.
     - Draw fullscreen textured quad (`GL_TEXTURE_EXTERNAL_OES` shader, already proven in `native/lodos-wl/src/bin/ahb_selftest.rs`) and call `eglSwapBuffers`.
     - Create release fence via `eglDupNativeFenceFDANDROID` and send `OP_RELEASE(slot_id, release_fd)`.
   - Keep `native/lodos-wl/src/framebuffer.rs` intact for `--features headless` PC captures (add a GLES FBO `glReadPixels` path only for headless PPM dumps).
4. **Update `DmabufHandler` in `native/lodos-wl/src/lib.rs` (`L853-L862`)**:
   - Once Phase 2 `zwp_linux_dmabuf_v1` integration is desired, map incoming `Dmabuf` objects backed by host-allocated slots to the same `AhbSlot` table instead of calling `notifier.failed()`.

---

## Fallback to wl_shm

Zero-copy must fail closed to the existing `wl_shm` path with zero user-visible breakage:
- **Opt-out switch**: `LODOS_ZERO_COPY=0` disables the AHB socket listener and forces `wl_shm`.
- **Negotiation fallback**: If `/run/lodos-host/ahb-wsi.sock` does not exist, `OP_HELLO` times out (>500 ms), `OP_ALLOC_SLOT` returns an error (e.g. `dmabuf` fd finder fails on an unknown vendor gralloc), or guest `vkAllocateMemory(DMA_BUF_BIT_EXT)` returns `VK_ERROR_INVALID_EXTERNAL_HANDLE`, `native/vk-bridge/icd/wsi_wayland.c` logs one warning (`WSI: AHB zero-copy unavailable (<reason>), falling back to wl_shm`) and creates a normal `wl_shm` swapchain.
- **Runtime / resize fallback**: On `ANativeWindow` loss (`surfaceDestroyed`) or `EGL_CONTEXT_LOST`, `lodos-wl` destroys cached `GlTexture` objects, returns `OP_RELEASE` for pending slots, and accepts `wl_shm` commits seamlessly on the same `wl_surface` (`native/lodos-wl/src/lib.rs` continues supporting `wl_shm` buffers alongside AHB slots).

---

## Test plan

### 1. PC first (no Android device, pure host + headless `lodos-wl`)
- **Protocol & slot-lifecycle unit tests (`cargo test` in `native/lodos-wl`)**: Test `ahb_proto` encode/decode, `SCM_RIGHTS` fd passing, triple-buffer slot recycling, and client-disconnect cleanup using `memfd` in place of AHB.
- **End-to-end PC headless test (`lavapipe` / `llvmpipe` or Intel Arc)**:
  - Host `lodos-wl --features headless` allocates `dma_heap`/GBM/`memfd` buffers in PC mock mode; guest Vulkan test client imports via `VK_EXT_external_memory_dma_buf` (on Intel Arc/lavapipe) or `memfd` mock, renders a known solid/checker pattern, presents via `OP_PRESENT`, and verifies `Framebuffer` PPM pixel checksum via `tools/wlctl.py` + `scripts/ppm2png.py`.
  - Verify fallback: run with `LODOS_ZERO_COPY=0` and confirm identical visual output via `wl_shm`.

### 2. Tablet (Adreno 740, Turnip KGSL — `scripts/tablet-ahb-selftest.sh`)
- **Cross-process probe**: Host process allocates an AHB, extracts `dmabuf_fd`, sends it via `SCM_RIGHTS` into `proot` Debian guest (`scripts/tablet-guest-turnip.sh`); guest Turnip imports `dmabuf_fd` via `VK_EXT_external_memory_dma_buf`, clears it magenta (`0xffff00ff`), exports `acquire_sync_fd`, and host verifies `AHardwareBuffer_lock` + `import_ahb` GLES readback sees `255,0,255,255`.
- **Full `lodos-wl` + `phoc` / `vkcube` benchmark**: Measure FPS vs the `wl_shm` baseline (~40–50 FPS) and verify non-`-1` acquire/release fence fds in logs and zero leaks across 20 resize cycles.

### 3. Phone (POCO X7 Pro, Mali-G720, PanVK-kbase — `scripts/phone-guest-panvk.sh`)
- **Cross-process `kbase` `MEM_IMPORT` probe (critical gate from `docs/research/mali-ahb-import.md`)**: Run at `org.lodos.app` app UID (not only `adb` shell UID!). Host allocates AHB, extracts `data[1]` `dmabuf_fd` (`mtk_mm-uncached`), sends via `SCM_RIGHTS` into `proot` guest; guest PanVK-kbase (`scripts/build-panvk-jim-glibc.sh`) imports via `VK_EXT_external_memory_dma_buf` (`KBASE_IOCTL_MEM_IMPORT`), clears magenta, exports `SYNC_FD`, host samples via `ahb_import.rs` and verifies pixel value.
- **Soak test**: Run `glesprobe` / `vkcube` / `phosh` desktop at 60 FPS for 5 minutes; assert stable RSS/fd count (`ls /proc/<pid>/fd | wc -l`) and clean fallback when `LODOS_ZERO_COPY=0`.

---

## Risks

1. **Cross-process `KBASE_IOCTL_MEM_IMPORT` under `proot` (High, Mali-specific)**: `docs/research/mali-ahb-import.md` confirmed `kbase` dma-buf import works in-process, but cross-process import of a host AHB `dmabuf` from a `proot` glibc child is **unverified** on device. Mitigation: Task 2 is a minimal standalone probe before any WSI integration; `wl_shm` fallback stays active if it fails.
2. **Stride / alignment / cache-coherency mismatch (Medium)**: Gralloc may align `stride_bytes` to 64/128/256 bytes or select compressed AFBC unless `CPU_WRITE_OFTEN` / linear usage is requested. Mitigation: Always pass `stride_bytes` from `AHardwareBuffer_describe` into `VkSubresourceLayout::rowPitch` and start with `DRM_FORMAT_MOD_LINEAR`.
3. **Vendor gralloc `native_handle_t` layout variations (Medium)**: MediaTek puts the `dmabuf` at `data[1]`, Qualcomm at `data[0]`, other OEMs may differ. Mitigation: Never index blindly; probe `/proc/self/fd`, size via `lseek`, and `DMA_BUF_IOCTL_SYNC`, falling back to `wl_shm` if no fd passes validation.
4. **Fence fd leaks (`EMFILE`) or deadlocks on resize (Medium)**: Unclosed `SYNC_FD` fds quickly exhaust the 1024-fd limit; waiting on a fence from a crashed guest hangs the host render thread. Mitigation: Wrap every fd in Rust `OwnedFd`, cap host wait timeouts (`eglClientWaitSyncKHR` fallback warning at 100 ms), and free all slots on socket EOF.
5. **Android 15+ `ASurfaceControl_createFromWindow` bug (Low for EGL path)**: `docs/research/zero-copy-display.md` notes Android 15 issue 320706287 affects `ASurfaceControl_createFromWindow`. Mitigation: Use `eglCreateWindowSurface(ANativeWindow)` + `eglSwapBuffers` first (works across API 29–36); treat `ASurfaceTransaction_setBuffer` as an optional Phase 2 optimization.
6. **SELinux at app UID vs shell UID (Medium)**: Probing `/proc/self/fd` or `DMA_BUF_IOCTL_SYNC` must be verified under `untrusted_app` (`org.lodos.app`), not only `adb` shell (`uid 2000`).

---

## Task breakdown

1. **T220-1 (PC, Rust)**: Add `ahb_proto.rs` under `native/lodos-wl/src/` (`SOCK_SEQPACKET` wire protocol, `SCM_RIGHTS` helpers, `OwnedFd` safety) and unit tests (`cargo test`). *Accept*: roundtrip tests for all 6 opcodes + fd passing + disconnect cleanup pass on PC.
2. **T220-2 (Phone + Tablet, C probe)**: Standalone cross-process probe (`tools/ahbprobe/` extension): host allocates AHB, finds `dmabuf_fd`, sends via `SCM_RIGHTS` into `proot` guest; guest Turnip (tablet) and PanVK-kbase (phone) import via `VK_EXT_external_memory_dma_buf`, clear magenta, export `SYNC_FD`, host verifies pixels. *Accept*: `CROSS_PROC_DMABUF_OK px=255,0,255,255` on both devices.
3. **T220-3 (Android, Rust)**: Add `ahb_pool.rs` under `native/lodos-wl/src/` (`AHardwareBuffer_allocate`, Mali-safe `dmabuf` fd extractor, triple-buffer slot table) + `ahb-selftest` extension verifying safe fd extraction on phone/tablet. *Accept*: `AHB_DMABUF_FIND_OK` with verified `stride_bytes` and zero fd leaks over 100 alloc/free cycles.
4. **T220-4 (Android, Rust)**: Wire EGL `SurfaceView` presenter + `EGL_ANDROID_native_fence_sync` acquire/release fences into `native/lodos-wl/src/lib.rs` using `native/lodos-wl/src/ahb_import.rs`. *Accept*: host renders 120 frames from a local AHB test producer onto `DisplayActivity` with non-`-1` fences and >=55 FPS.
5. **T220-5 (Guest C, `vk-bridge`)**: Update `native/vk-bridge/icd/wsi_wayland.c` to negotiate `ahb-wsi.sock` (`OP_HELLO`/`OP_ALLOC_SLOT`/`OP_PRESENT`/`OP_RELEASE`) with automatic `wl_shm` fallback (`LODOS_ZERO_COPY=0`). *Accept*: `vkcube` / triangle fixture renders zero-copy on PC mock and tablet/phone, and passes fallback check when `LODOS_ZERO_COPY=0`.
6. **T220-6 (Android app glue, Kotlin)**: Bind `<filesDir>/display/ahb-wsi.sock` in `android/app/src/main/java/org/lodos/app/session/DesktopLaunchPlan.kt` and `GuestLaunch.kt`, plus JVM unit tests. *Accept*: `./gradlew testDebugUnitTest` passes and launch plan includes bind + `LODOS_AHB_WSI_SOCK`.
7. **T220-7 (Guest compositor, wlroots)**: Add `LODOS_WLR_AHB=1` render-target option to `patches/wlroots/0001-lodos-nodrm-gles2-shm-readback.patch` (or new `0003` patch) so nested `phoc` presents directly into host AHB slots without `glReadPixels`. *Accept*: `phosh` + `foot` on tablet/phone logs `ZERO_COPY_PRESENT` with FPS > `wl_shm` baseline and intact upright orientation.
