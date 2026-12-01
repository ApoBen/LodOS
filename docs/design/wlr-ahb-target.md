# wlroots AHB render target for nested phoc (T220-7)

Docs-only design. Goal: with `LODOS_WLR_AHB=1`, nested `phoc` (wlroots 0.18.2 + `patches/wlroots/0001-lodos-nodrm-gles2-shm-readback.patch`) renders its output directly into host-allocated AHB/dmabuf slots obtained over `ahb-wsi.sock`, then sends `OP_PRESENT`, instead of `glReadPixels` into `wl_shm`. The existing SHM readback remains the default and the automatic fallback.

Related: `docs/design/wsi-ahb-export.md` (Option C, protocol), `native/vk-bridge/icd/ahb_wsi_client.{c,h}` (guest protocol helper), `native/lodos-wl/src/ahb_pool.rs` / `ahb_server.rs` (host slot pool / `PresentSink`), `docs/research/zero-copy-display-labwc.md` (T174 study of the same allocator idea).

## Upstream study

Three Xtr126 repositories matter; only one is a code source:

| Repo | Commit | License | Native implementation |
| :--- | :--- | :--- | :--- |
| `https://github.com/Xtr126/wlroots-android-bridge` | `52178bb20b1672a63a765c9a2666cb04163cdfee` | GPL-3.0 (root `LICENSE`) | JNI stubs only at HEAD (`tinywl/src/main/cpp/labwc.cpp`, 22 lines of `TODO`); Android UI, AIDL and Gradle build are real |
| `https://github.com/Xtr126/labwc-android` | `18eaeb78f36680d2a45d89815ae5a14b86d276d2` | GPL-2.0 (root `LICENSE`) | current implementation: `src/android/ahb_wlr_allocator.c`, `src/android/buffer_utils.cpp`, `src/android/android_output.c`, `src/android/buffer_presenter.cpp` |
| `https://github.com/Xtr126/tinywl-ANativeWindow` | `0af098ce0196e68bf96133e7b7a1eaf3e1a09a46` | GPL-3.0 (root `LICENSE`) | older self-contained version of the same allocator (`ahb_wlr_allocator.c`, `buffer_utils.cpp`, `tinywl.c`) |

`wlroots-android-bridge` is therefore an architecture reference, not a patch base: its README documents the trick (allocate `AHardwareBuffer` with GPU usage, extract the gralloc handle into `wlr_dmabuf_attributes`, render with wlroots, hand the AHB to `ASurfaceTransaction_setBuffer`), and points at `labwc-android` for the code. A full-history clone shows the allocator was never in the bridge repo.

What the upstream path does, in order:

1. **Allocation** (`labwc-android/src/android/ahb_wlr_allocator.c:36-69`): `AHardwareBuffer_allocate` with `R8G8B8X8_UNORM`/`R8G8B8A8_UNORM`, usage `GPU_SAMPLED_IMAGE | COMPOSER_OVERLAY | GPU_FRAMEBUFFER`; wraps the AHB into a `struct wlr_buffer` (`buffer_impl.get_dmabuf`) and converts the native handle to `struct wlr_dmabuf_attributes` via `AHardwareBuffer_getDmabufAttributes` (`buffer_utils.cpp:75-106`).
2. **Handle conversion** (`buffer_utils.cpp:83`): blindly casts `AHardwareBuffer_getNativeHandle()` to `struct cros_gralloc_handle` (minigbm layout, `cros_gralloc_handle.h`, BSD-3 ChromiumOS) and reads `fds[i]`, `strides[i]`, `offsets[i]`, `format_modifier`.
3. **Rendering**: the allocator advertises `WLR_BUFFER_CAP_DMABUF`; wlroots' gles2 renderer imports the dmabuf with `wlr_egl_create_image_from_dmabuf` + `glEGLImageTargetRenderbufferStorageOES` and renders the scene into it. No custom draw path.
4. **Presentation** (`android_output.c:12-40`, `buffer_presenter.cpp:91-160`): `wlr_scene_output_build_state(..., options.swapchain = ahb_swapchain)` with a **single-slot** swapchain, then `ASurfaceTransaction_setBuffer(surface_control, ahb, -1)` and `apply`. Fences are always `-1`; there is no release callback in the pre-API-36 path and no wait before re-rendering the slot (`docs/research/zero-copy-display-labwc.md` lines 20-41).

Reusable vs not:

- **Reusable (pattern, ~100 lines)**: the `wlr_buffer` wrapper (`base`, `wlr_dmabuf_attributes`, `get_dmabuf`) and the `wlr_allocator` skeleton from `tinywl-ANativeWindow/ahb_wlr_allocator.c` (GPL-3.0). For LodOS it must be changed to import host fds rather than allocate AHB.
- **Not reusable — AHB allocation/gralloc parsing**: `AHardwareBuffer_allocate` needs Bionic `libandroid`/ugralloc, absent in the glibc `proot` guest; `cros_gralloc_handle` casts only work on minigbm, and Mali-G720 puts the dmabuf at `data[1]` (`docs/research/ahb-dmabuf.md`). LodOS allocation is host-side (Option C), so the guest never sees an `AHardwareBuffer`.
- **Not reusable — `ASurfaceTransaction_setBuffer`**: host-side presentation; `lodos-wl` already owns the AHB and imports it via `native/lodos-wl/src/ahb_import.rs`. Copying it would duplicate T220-4.
- **Not reusable — code licensing**: `labwc-android` is GPL-2.0 (root LICENSE v2, no per-file headers); GPL-2.0-only is incompatible with LodOS GPL-3.0-or-later, so it is read-only reference. `cros_gralloc_handle.h` is BSD-3 and could be copied with its notice, but is unnecessary here.
- **Known defects not to copy**: single output slot and no acquire/release fences (`docs/research/zero-copy-display-labwc.md` lines 37-41). LodOS uses 3 slots and explicit `SYNC_FD` fences.

## Design

### Switch and negotiation

`LODOS_WLR_AHB=1` is the only new switch. It is checked together with `LODOS_WLR_NODRM=1`; without no-DRM surfaceless EGL there is no renderer at all, so `LODOS_WLR_AHB=1` alone logs one warning and behaves exactly like today. Unset/`0` keeps the current SHM path byte-for-byte.

At renderer setup the guest opens `$LODOS_AHB_WSI_SOCK` (default `/run/lodos-host/ahb-wsi.sock`) with the existing C client (`ahb_wsi_client_connect` + `ahb_wsi_client_hello`, `AHB_WSI_DEFAULT_MAX_SLOTS=3`). A new HELLO reply capability bit is required: `flags & AHB_WSI_CAP_SURFACE_PRESENT` (bit 2). Protocol v1 hosts currently return `flags = 0`; if the bit is absent, the guest logs `ZERO_COPY unavailable (host lacks surface present)` and uses SHM. This keeps protocol compatibility (unknown flags are ignored by old clients) and makes the host rollout safe. A `hello` timeout of 500 ms, a missing socket, or `OP_ALLOC_SLOT.status != 0` all fall back before the first frame.

### Surface identity

`OP_PRESENT` needs to name the wayland surface it belongs to. Phase 1 uses the Wayland object id:

- The guest sends `surface_id = wl_proxy_get_id(output->surface)` (the server-side object id of phoc's nested output surface).
- The host matches the `SOCK_SEQPACKET` peer via `SO_PEERCRED` pid to the Wayland client (`wl_client_get_credentials`), then finds that resource id among its `wl_surface`s. Under `proot` this works because proot uses ptrace, not a pid namespace; a real pid namespace would break it and must fall back.
- Phase 1 assumes exactly one nested output per connection (`own_surface == true`, no `wl_surface` reuse). Multi-output is explicitly out of scope; a second output on the same socket falls back to SHM.

The host must also treat `OP_PRESENT` as the surface content (composite the slot into the same place where the `wl_surface` would be drawn) instead of requiring `wl_surface.attach`. That host change belongs to T220-4/T220-5; until it exists, the capability bit stays off. The guest still commits an empty `wl_surface` after `OP_PRESENT` (no attach) so frame callbacks, configure acks and subsurface ordering keep working; on the first enable it attaches a 1x1 `wl_shm` transparent buffer only if the host requires a mapped surface, and drops it when the capability bit is present.

### Custom `wlr_allocator`

New `struct wlr_ahb_slot_allocator` (one per output) and `struct wlr_ahb_slot_buffer`:

```c
struct wlr_ahb_slot_buffer {
    struct wlr_buffer base;
    struct wlr_dmabuf_attributes dmabuf; /* imported host fd, not an AHardwareBuffer */
    uint32_t slot_id, surface_id;
    int release_fence_fd; /* from OP_RELEASE, -1 if none */
    struct wl_list link;  /* allocator.buffers */
};

struct wlr_ahb_slot_allocator {
    struct wlr_allocator base; /* WLR_BUFFER_CAP_DMABUF */
    struct ahb_wsi_client client;
    uint32_t surface_id;
    struct wl_event_source *sock_source;
    struct wl_list buffers;
};
```

- `create_buffer(width, height, format)`: send `OP_ALLOC_SLOT(surface_id, width, height, DRM_FORMAT_ABGR8888|XBGR8888, LINEAR)`, read `OP_ALLOC_REPLY`, duplicate/own the returned dmabuf fd, and fill `wlr_dmabuf_attributes` from the reply: `width`, `height`, `format = reply.drm_fourcc`, `modifier = reply.drm_modifier`, `n_planes = 1`, `fd[0] = slot.fd`, `offset[0] = 0`, `stride[0] = reply.stride_bytes`. Then `wlr_buffer_init(&buf->base, &buffer_impl, width, height)`. This call is synchronous; it runs only at output configure/resize (3 slots), never per frame, so the blocking round-trip is acceptable.
- `get_dmabuf` returns the stored `wlr_dmabuf_attributes`; there is no `begin_data_ptr_access`. `WLR_BUFFER_CAP_DMABUF` is therefore the only capability.
- `destroy` sends `OP_FREE_SLOT` best-effort, closes the fd, removes the buffer from the list, and on allocator destroy closes the socket.
- If the reply format/stride does not match the request, or `OP_HELLO` did not negotiate the capability, `create_buffer` returns `NULL`, which makes wlroots fail output configuration and the caller fall back to the unpatched path.

The gles2 renderer needs no new draw code: it already imports any `wlr_buffer` that returns dmabuf attributes. Only the no-DRM caps/formats logic from patch 0001 must change: with `LODOS_WLR_AHB=1`, renderer caps stay `WLR_BUFFER_CAP_DMABUF` (not the SHM-only caps), `gles2_get_render_formats()` advertises `ABGR8888`/`XBGR8888` with `DRM_FORMAT_MOD_LINEAR`, and EGL's `EGL_EXT_image_dma_buf_import` must be present (the current `nodrm` early-return that skips the extension check is kept only for the SHM path). The surfaceless EGL display from 0001 is reused as-is.

### Present path

`backend/wayland/output.c:output_commit()` (patch 0001 already touches `SUPPORTED_OUTPUT_STATE` there) gets an AHB branch after `output_test()`:

1. If `state->committed & WLR_OUTPUT_STATE_BUFFER` and `try_get_lodos_ahb_buffer(state->buffer)` matches, skip `get_or_create_wl_buffer()`/`import_dmabuf()`/`wl_surface_attach()` entirely. The parent compositor does not advertise `linux-dmabuf` today (`DmabufHandler` fails in `native/lodos-wl/src/lib.rs`), so the old branch would always fail in this mode.
2. Take one `wlr_buffer_lock()` for the in-flight frame (so the swapchain slot cannot be recycled before `OP_RELEASE`), then send `OP_PRESENT(surface_id, slot_id, acquire_fence_fd)`.
3. Acquire fence: if `EGL_ANDROID_native_fence_sync` and `eglDupNativeFenceFDANDROID` are available, `glFlush()`, `eglCreateSyncKHR(EGL_SYNC_NATIVE_FENCE_ANDROID)`, `eglDupNativeFenceFDANDROID`, send the fd under `FLAG_HAS_FD`, then destroy the EGL sync. Otherwise call `glFinish()`, send no fd (`flags = 0`) and log once `ZERO_COPY_PRESENT sync=cpu`. The CPU fallback is still copy-free (no readback, no memcpy) and is what the PC/llvmpipe test uses.
4. Commit the surface without a buffer (`wl_surface_commit`) and keep the existing frame-callback/presentation-feedback code.

`OP_RELEASE` is read on an `wl_event_loop` fd source created by the allocator: `slot_id` maps to the in-flight buffer, its optional release fence fd is stored, `wlr_buffer_unlock()` is called (this emits `events.release` and frees the swapchain slot), and a pending frame waits for the fd in `create_buffer`/acquire only if no `OP_RELEASE` has arrived yet. The wait is bounded (100 ms, then log and proceed) to avoid hanging on a dead host. `OP_FREE_SLOT` on resize/teardown frees the host AHB and cached GL texture.

### Orientation, resize, fallback

- **Orientation**: rendering is the normal wlroots dmabuf render-target path (same as a DRM output); GL row order plus the host's EGL import convention already match, so `FLAG_Y_INVERTED` stays `0`. The 0001 `WL_OUTPUT_TRANSFORM_FLIPPED_180` workaround belongs only to the SHM texture FBO and is not applied to `wlr_ahb_slot_buffer` (the `shm_target` flag stays false). The device test must still verify upright output versus the SHM baseline.
- **Resize**: wlroots destroys and recreates the output swapchain, so the old `wlr_ahb_slot_buffer`s are destroyed (`OP_FREE_SLOT`) and 3 new slots are requested at the new size. The `AllocSlot` reply's `stride_bytes` is authoritative; never assume `width * 4`.
- **Fallback**: env unset, no socket, no capability bit, HELLO/ALLOC error, EGL dmabuf import failure, or `create_buffer` returning `NULL` all leave the 0001 path untouched, including the `glReadPixels` readback and its frame logging. No global state is mutated before the first successful slot import.
- **No host changes here**: this task only designs the guest side. The host-side `OP_PRESENT` surface binding and composition are prerequisites that gate the capability bit.

## Patch plan

One new patch against pinned wlroots `cda69b696d65a53d5d5e75dfed059a3803e0d700` (0.18.2): `patches/wlroots/0003-lodos-ahb-slot-render-target.patch`. It applies after 0001 (and 0002, which is unrelated), and `scripts/check-patches.sh` must list it in `patches/wlroots/README.md` with the same what/why/test/upstreamable fields as 0001/0002.

| File | Change | Est. lines |
| :--- | :--- | :--- |
| `render/lodos_ahb_client.c` (new) | minimal v1 client: connect/HELLO/alloc/present/release/free over `SOCK_SEQPACKET` with `SCM_RIGHTS`; derived from our `native/vk-bridge/icd/ahb_wsi_{client,proto}.c` (GPL-3.0-or-later), kept in sync manually | 220 |
| `include/render/lodos_ahb.h` (new) | allocator/buffer structs, `wlr_lodos_ahb_allocator_create()`, `try_get_lodos_ahb_buffer()`, capability flag | 40 |
| `render/lodos_ahb.c` (new) | `wlr_allocator` + `wlr_buffer` implementation, slot import, release fd source | 260 |
| `render/meson.build` | add the two C files | 2 |
| `include/wlr/types/wlr_output.h` | `uint32_t lodos_ahb_surface_id;` field | 1 |
| `backend/wayland/output.c` | set surface id at output create; AHB branch in `output_commit()`; `output_get_formats()` returns AHB formats under the switch | 55 |
| `types/output/render.c` | allow the AHB allocator despite the wayland backend advertising SHM caps; install it in `wlr_output_init_render()` | 15 |
| `render/gles2/renderer.c` | DMABUF caps + ABGR/XBGR formats under `LODOS_WLR_AHB=1`; keep surfaceless EGL | 15 |
| `render/gles2/pass.c` | no change expected (dmabuf path already renders); guard the SHM readback so it never runs for slot buffers | 3 |
| **Total** | | **~610** |

Build-script follow-up (separate task, not done here): `scripts/pc-build-wlroots-nodrm-guest.sh`, `scripts/tablet-wlroots-build.sh` and `scripts/phone-wlroots-build.sh` currently copy only 0001 (+0002) and must also copy/apply 0003. Until then the patch can be tested by applying it manually in the guest build tree.

PC test environment: build 0001+0003 inside the Debian PC guest, run `lodos-wl --features headless` with its AHB listener (`scripts/ahb-e2e-test.sh --lodos-wl` proves the host side), set `LODOS_WLR_AHB=1`, and drive wlroots against `MemfdAllocator` slots. The 3-slot import/EGLImage path requires a real GL driver with `EGL_EXT_image_dma_buf_import` (the Arc runner used by T089); llvmpipe cannot import dmabuf, so the GPU test must skip rather than claim success. Live `lodos-wl` + phoc capture is compared against the SHM output with `scripts/ppm2png.py`/`tools/wlctl.py`.

## Tasks

1. **T260-1 (PC, wlroots C)**: add `render/lodos_ahb_client.c` + `render/lodos_ahb.c` allocator with slot import, present, release, free. *Accept (PC, no GPU)*: a unit test linked against the existing Rust `MemfdAllocator` mock server creates 3 slots, verifies `get_dmabuf` (fd/stride/format), presents once, receives `OP_RELEASE`, and frees all slots; `OP_ALLOC` before HELLO and missing capability both return `NULL` and log fallback. Run via `scripts/check-patches.sh` + a C test make target; no pixels required.
2. **T260-2 (GPU runner)**: make gles2 render into imported slot buffers and export the acquire fence. *Accept (Arc runner)*: standalone `wlr_renderer` test renders a red 64x64 frame into a `MemfdAllocator` slot, host reads the memfd and reports `ZERO_COPY_RENDER_OK px=255,0,0,255`; with the fence extension absent it logs `ZERO_COPY_PRESENT sync=cpu` and still passes.
3. **T260-3 (integration)**: wire the backend `output_commit()` branch, surface id, HELLO capability bit and `output_get_formats()`. *Accept (PC headless)*: nested phoc with `LODOS_WLR_AHB=1` logs `ZERO_COPY_PRESENT slot=` once per frame against a host mock that advertises the capability, while `LODOS_WLR_AHB=0` produces the existing `LODOS_NODRM shm commit` lines and identical PPM checksums (fallback equivalence).
4. **T260-4 (device)**: release-fence backpressure, resize, fd-leak checks, orientation and the real-host capability gate. *Accept (tablet/phone)*: `phosh` + `foot` logs `ZERO_COPY_PRESENT` at > wl_shm FPS, upright screenshot matches the SHM baseline, fd count stable over 20 resize cycles, and `LODOS_WLR_AHB` unset reproduces the current path.
5. **T260-5 (build)**: apply 0003 in the three wlroots build scripts and document it in `patches/wlroots/README.md`. *Accept (PC)*: `scripts/check-patches.sh` prints `patches ok` and a clean rebuild contains `wlr_lodos_ahb_allocator_create`; `git apply --check` succeeds on the pinned commit.

## License

- `Xtr126/wlroots-android-bridge` @ `52178bb20b...` — GPL-3.0 (repo `LICENSE`). Only README/architecture studied; no file copied at HEAD (native files are stubs).
- `Xtr126/labwc-android` @ `18eaeb78f3...` — GPL-2.0-only (`LICENSE` v2, no per-file headers). Read-only reference; **do not copy** any part into LodOS (GPL-3.0-or-later). The allocator is reimplemented from the protocol and the GPL-3.0 sample below.
- `Xtr126/tinywl-ANativeWindow` @ `0af098ce01...` — GPL-3.0 (repo `LICENSE`). `ahb_wlr_allocator.c` / `ahb_wlr_allocator.h` (no per-file headers) are the source for the `wlr_buffer`/`wlr_allocator` shape; our version replaces AHB allocation with fd import, so the copied portion is limited to the interface skeleton. Compatible with LodOS GPL-3.0-or-later; record URL + commit + GPL-3.0 in `THIRD_PARTY.md` if any line is copied verbatim.
- `labwc-android/src/android/cros_gralloc_handle.h` — BSD-3-Clause ChromiumOS; not copied (guest never parses gralloc handles).
- wlroots 0.18.2 @ `cda69b696d...` — MIT; modified via `patches/wlroots/0003-lodos-ahb-slot-render-target.patch` under the existing patch process.
- `native/vk-bridge/icd/ahb_wsi_{client,proto}.c` — GPL-3.0-or-later, LodOS-owned; vendored into `render/lodos_ahb_client.c` under the same license (keep the SPDX header and a sync comment).
