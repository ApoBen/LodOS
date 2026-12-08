# Phone zero-copy present (T289)

Spike + script: `scripts/phone-phoc-ahb.sh <on|off>` (logs `build/t289/<mode>/`, screenshots `docs/screens/T289-zc-{on,off}.png`).

## What ran
- Headless aarch64 `lodos-wl` as Android shell uid (`--features headless`), 720x1600, AHB-WSI listener `LODOS_AHB_WSI_SOCK=@/run/host-xdg/ahb.sock`, slots allocated from `/dev/dma_heap/mtk_mm` (`LODOS_AHB_DMAHEAP=mtk_mm`; `mtk_mm-uncached` also works). Not udmabuf: `/dev/udmabuf` is not usable by the shell uid, the dma-heap is.
- Guest (proot Debian trixie): phoc gles2 on Mesa zink over PanVK (`GL renderer: zink Vulkan 1.4(PanVK-G720 MC7 (MESA_PANVK))`), patched wlroots 0.18 in `/opt/wlr-lodos` (patch 0003), `LODOS_WLR_AHB=1` (on) / `0` (off), phoc `-E` wrapper starts glmark2 inside the session.
- PanVK advertises `VK_EXT_external_memory_dma_buf`, `VK_EXT_image_drm_format_modifier`, `VK_KHR_external_memory_fd`; zink EGL has `EGL_EXT_image_dma_buf_import(_modifiers)`. DMA-BUF import of the slots works with LINEAR modifier; no fallback.

## FPS (10 s glmark2 `build` scene, 720x1600)
Metric: glmark2's own `FPS:` (client frames completed) = "FPS" column; phoc-side rate from the phoc log (on: `ZERO_COPY_PRESENT` lines/s; off: `LODOS_NODRM shm commit` frame counter/s, logged every 60 frames) is informational.

| mode | FPS (glmark2) | phoc present rate | ZC_COUNT |
|---|---|---|---|
| on  (zero-copy) | 13 | 10.7 | 133 |
| off (SHM readback) | 13 | 12.8 | 0 |

The client is `llvmpipe` (CPU) on purpose: NODRM phoc has no linux-dmabuf global, so a zink/PanVK client draws nothing visible (black frame in both modes); a swrast client uses wl_shm. The client is CPU-bound, so FPS does not separate the modes; this run proves the path works, not a speedup. A GPU client needs a dmabuf-capable compositor global (not in scope).

## Problems hit and fixes
1. Socket naming: guest `libunix2abstract` only special-cases `wayland-0` and `lodos-wl`; the wayland socket must be called `lodos-wl` (else `Connection refused`).
2. Shell uid cannot create path sockets: `bind_listener` now accepts `@name` (abstract); the guest path `/run/host-xdg/ahb.sock` is rewritten by u2a to `@/run/host-xdg/ahb.sock`.
3. `#[cfg(target_os = "linux")]` gates excluded the AHB serve loop and allocators on Android (`LODOS_WSI_PATH=shm reason=hello_failed:Broken pipe` -> fallback): now `any(linux, android)`.
4. bionic `ioctl` takes an `int` request: `UDMABUF_CREATE as _`.
Also: stop `org.lodos.app` first (its `@lodos-wayland-0` collides with phoc's own socket -> segfault); clients need `unset EGL_PLATFORM` (phoc exports `surfaceless`).

## Caveats
- The app launcher path is not wired: `DesktopLaunchPlan` sets no `LODOS_WLR_AHB` and uses pixman on panvk; the app rootfs lacks `/opt/wlr-lodos`; the app's lodos-wl needs `LODOS_AHB_DMAHEAP` (and the abstract `@` AHB socket).
- `AHB_WSI_SUM` logs only every 60 frames; content check is the screenshot (non-black in both modes).
- `Basic output test failed for WL-1` appears in on and off mode (pre-existing).

## Recommendation
Keep the `zeroCopy` default OFF. The path works and is stable (no fallback/crash over 10 s) but shows no measurable gain yet; revisit with a GPU (dmabuf) client and CPU-load measurement before enabling.

## GPU clients (T316)

Patch `patches/wlroots/0004-lodos-nodrm-linux-dmabuf-v3.patch`: NODRM phoc now advertises `zwp_linux_dmabuf_v1` **v3** (format/modifier events, no feedback, no main device; 50 formats from zink EGL). Verified on phone: clients bind it (`wl_registry.bind(... "zwp_linux_dmabuf_v1", 3)` and receive `modifier` events). Mesa WSI binds dmabuf for version >= 3 and reads feedback only for >= 4, so no DRM device is needed.

| mode | CLIENT_RENDERER | DMABUF | FPS |
|---|---|---|---|
| Debian Mesa 25.0.7 EGL, zink/PanVK | zink Vulkan 1.4 (PanVK-G720 MC7) | 0 (EGL swrast path: GPU render + wl_shm copy) | 13-15 |
| LIBGL_ALWAYS_SOFTWARE=1 | llvmpipe | 0 | 11-14 |
| patched Mesa 26.2.5 EGL (LIBGL_KOPPER_DRI2=1, `/opt/mesa-lodos`) | no GL renderer reported (client segfaulted during startup) | 0 | 0 |
| software comparison after the GPU client exited | llvmpipe (LLVM 19.1.7, 128 bits) | 0 | 12 |
| T316 attempt 4, T343 PanVK Wayland WSI + patched Mesa 26.2.5 | zink Vulkan 1.4 (Mali-G720 MC7, MESA_PANVK) | 0 (`wl_shm` selected; zero linux-dmabuf params) | GPU 16, SW 15 |
| T316 attempt 6, kbase PanVK + patched Mesa 26.2.5 | zink Vulkan 1.4 (Mali-G720 MC7, MESA_PANVK) | 1 (16 linux-dmabuf params) | GPU unavailable (CSF fatal `0xC1`, `VK_ERROR_DEVICE_LOST`); SW 12 |
| T316 attempt 8, kbase PanVK with 64-bit provoking-vertex helper address patch | zink Vulkan 1.4 (Mali-G720 MC7, MESA_PANVK) | linux-dmabuf create requests visible in raw trace; acceptance counter did not flush | GPU unavailable (CSF fatal `0xc1`, `VK_ERROR_DEVICE_LOST`); SW unavailable; 3 `ZERO_COPY_PRESENT` frames |
| T316 attempt 9, same patched kbase PanVK | zink Vulkan 1.4 (Mali-G720 MC7, MESA_PANVK) | 1 (4 `create_params`/`create_immed` cycles in raw trace) | GPU unavailable (CSF fatal `0xc1`, sideband `0x6e000`, then `VK_ERROR_DEVICE_LOST`); SW unavailable; 3 `ZERO_COPY_PRESENT` frames |
| T316 final (T385 fix: patch 0006 sync-fd export without `/dev/sw_sync`, headless lodos-wl rebuilt) | zink Vulkan 1.4 (Mali-G720 MC7, MESA_PANVK) | 1 (16 linux-dmabuf params, WSI=dmabuf) | GPU 18, SW 13 (`orch/accept/T316.sh` PASS, CRASH=0, ZC_COUNT=307) |

Attempt 4 acceptance was rerun after T343. `CRASH=0`, screenshot captured, and `PANVK_DEBUG=no_crc` avoided the previously observed kbase CRC-init fault. Clearing inherited `MESA_VK_WSI_DEBUG` did not change presentation: the Vulkan Wayland queue still bound `wl_shm`, observed `zwp_linux_dmabuf_v1` v3, but sent no dmabuf bind/create-params requests. So this run confirms GPU rendering and clean WSI startup, but does not prove dma-buf presentation; `orch/accept/T316.sh` still fails its `DMABUF=1` check. Next diagnose why Mesa's runtime WSI selects its SHM device path despite the PanVK ICD and advertised v3 formats before another benchmark.

## Plan B sw-WSI

After T343 rebuilt `build/panvk-kbase-glibc/libvulkan_panfrost.so` with `-Dplatforms=wayland` (`VK_KHR_wayland_surface`), Mesa's Vulkan Wayland `sw` WSI path (`MESA_VK_WSI_DEBUG=sw`, GPU render via zink/PanVK + `wl_shm` CPU copy, no `bo_export`/linux-dmabuf needed) works on the phone without crashing.

Official runner (`GPU_CLIENT_ENV="MESA_VK_WSI_DEBUG=sw" bash scripts/phone-gpu-client.sh`, 720x1600 fullscreen, `desktop:effect=blur:blur-radius=5:passes=1:separable=true:windows=4`, `phoc` `WLR_RENDERER=pixman` matching the real phone app `DesktopLaunchPlan`, `/opt/mesa-lodos` Mesa 26.2.5 + `LIBGL_KOPPER_DRI2=1`):

- `CLIENT_RENDERER=zink Vulkan 1.4(Mali-G720 MC7 (MESA_PANVK))`
- `WSI=sw` (`DMABUF=0`, `DMABUF_REQUESTS=0`)
- `FPS_GPU=34`, `FPS_SW=9` (**3.78x** over `llvmpipe`)
- `APP_GPU=1` (`gnome-text-editor` GTK4 verified alive with `GskGLRenderer` on PanVK sw-WSI)
- `CRASH=0`, screenshot `docs/screens/T316-gpu-client.png`

Compositor & workload breakdown (720x1600 on phone, Dimensity 8400 8x A725 + Mali-G720 MC7):

| `phoc` config | Scene | GPU (`zink/PanVK`, `sw` WSI) | SW (`llvmpipe`) | Ratio |
|---|---|---|---|---|
| `WLR_RENDERER=pixman` (`AHB=0`) | `desktop:blur` (4 win) | 34–37 FPS | 9 FPS | 3.8–4.1x |
| `WLR_RENDERER=pixman` (`AHB=0`) | `build` (flat mesh) | 45 FPS | 34 FPS | 1.32x |
| `WLR_RENDERER=gles2` (`AHB=0`) | `desktop:blur` (4 win) | 19 FPS | 7 FPS | 2.71x |
| `WLR_RENDERER=gles2` (`AHB=1`) | `desktop:blur` (4 win) | 14 FPS | 7 FPS | 2.00x |
| Offscreen (no WSI/phoc) | `build` / `terrain` | 126 / 36 FPS | 84 / 1 FPS | 1.5x / 36x |

Key findings:
1. Running `phoc` with `WLR_RENDERER=pixman` for `wl_shm` clients is ~3x faster than `WLR_RENDERER=gles2` (45 vs 12–18 FPS) because `gles2` forces a redundant `wl_shm -> glTexImage2D -> GPU -> readback/AHB` roundtrip on every frame; the real phone app (`DesktopLaunchPlan.kt`) already uses `pixman` on PanVK.
2. GTK4 `GSK_RENDERER=ngl` requires `MESA_GLES_VERSION_OVERRIDE=3.0` and `GDK_GL=gles` on PanVK/zink (without them, zink reports ES 2.0 due to missing `fillModeNonSolid`/`shaderClipDistance`, causing `ngl` to fall back to `GskVulkanRenderer` which segfaults on PanVK). With those two vars, `gnome-text-editor` renders cleanly via `GskGLRenderer` on both `/opt/mesa-lodos` and stock Debian Mesa 25 (`APP_GPU=1`).
3. Future optimization: `wsi_select_host_memory_type` in Mesa drops `HOST_CACHED` when no memory type is both `HOST_COHERENT` and `HOST_CACHED`, picking PanVK `memType[1]` (uncached, 3.79 ms/4.6MB read) instead of `memType[2]` (`HOST_CACHED` + invalidate, 0.39 ms/4.6MB read).

Toggle & session wiring (`GuestSessionService.kt` and `scripts/phone-phosh-session.sh`):
- Default ON only when PanVK is selected/present (`/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json` readable; `LODOS_GPU_DRIVER=panvk` in the Android app): exports `MESA_VK_WSI_DEBUG=sw`, `GALLIUM_DRIVER=zink`, `MESA_LOADER_DRIVER_OVERRIDE=zink`, `MESA_GLES_VERSION_OVERRIDE=3.0`, `GDK_GL=gles`, `/opt/mesa-lodos` kopper vars when installed, and `GSK_RENDERER=ngl` (exported before `dbus-update-activation-environment --all`).
- Set `LODOS_PANVK_SW_WSI=0` to turn Plan B off (reverts to `GSK_RENDERER=cairo` fallback).
- Set `LODOS_GSK_RENDERER=cairo` (or `gl`) to override only the GTK4 renderer while keeping sw-WSI enabled.

## GPU crash ladder

Runner: `scripts/phone-gpu-ladder.sh` (PanVK-kbase `build/panvk-kbase-glibc`, `/opt/mesa-lodos` Mesa 26.2.5, NODRM phoc with linux-dmabuf v3, `PANVK_KBASE_DMA_HEAP=mtk_mm`).

```text
STEP_a=ok rc=0
RENDERER_a=Mali-G720 MC7
STEP_b=fail rc=1
RENDERER_b=none
STEP_c=fail rc=1
RENDERER_c=none
STEP_d=ok rc=0
RENDERER_d=zink Vulkan 1.4(Mali-G720 MC7 (MESA_PANVK))
STEP_e=crash rc=139
RENDERER_e=none
FIRST_CRASH=e
BT: #0 ?? (null-pc)
BT: #1 zink_kopper_displaytarget_create (libgallium-26.2.5.so)
BT: #2 resource_create.constprop (libgallium-26.2.5.so)
BT: #3 kopper_allocate_textures (libgallium-26.2.5.so)
BT: #4 dri_st_framebuffer_validate (libgallium-26.2.5.so)
```

**Diagnosis:** The SIGSEGV happens in `/opt/mesa-lodos/lib/libgallium-26.2.5.so` inside `zink_kopper_displaytarget_create` (inlined `kopper_CreateSurface`, `src/gallium/drivers/zink/zink_kopper.c:111`), which invokes `VKSCR(CreateWaylandSurfaceKHR)` via a NULL function pointer (`blr x4` -> `pc=0x0`). The root cause is not Mesa EGL or `MESA_VK_WSI_DEBUG=sw`, but the PanVK ICD itself: `scripts/build-panvk-kbase-glibc.sh` (and `scripts/build-panvk-jim-glibc.sh`) compiles `libvulkan_panfrost.so` with `-Dplatforms=` (empty), so PanVK does not implement or advertise `VK_KHR_wayland_surface` (`vulkaninfo --summary` lists only 18 instance extensions with `VK_KHR_surface`/`VK_EXT_headless_surface`/`VK_KHR_display`, and both `vkcube --wsi wayland` runs fail with `vkEnumerateInstanceExtensionProperties failed to find the VK_KHR_wayland_surface extension`). `eglinfo -B` passes because it initializes Wayland/surfaceless EGL without binding a `wl_surface` swapchain, whereas `glmark2-es2-wayland` triggers `kopper_CreateSurface` on first `eglMakeCurrent`. **Suggested fix:** rebuild `build/panvk-kbase-glibc` (and `panvk-jim-glibc`) with `-Dplatforms=wayland` (installing `libwayland-dev:arm64` and `wayland-protocols` in the PC cross rootfs so Mesa's Vulkan Wayland WSI — both dmabuf and `MESA_VK_WSI_DEBUG=sw` — is compiled into `libvulkan_panfrost.so`), and optionally guard `VKSCR(CreateWaylandSurfaceKHR)` against NULL in Zink so missing WSI extensions fail cleanly instead of crashing.

after T343: Rebuilt `build/panvk-kbase-glibc/libvulkan_panfrost.so` (`-Dplatforms=wayland`, `NEEDED: libwayland-client.so.0`; `vulkaninfo --summary` now reports 19 instance extensions including `VK_KHR_wayland_surface`) resolves the T340 `zink_kopper_displaytarget_create` NULL-pointer segfault completely: `STEP_e` (`glmark2-es2-wayland`) now passes with `GL_RENDERER: zink Vulkan 1.4(Mali-G720 MC7 (MESA_PANVK))` at 16 FPS (score 15) and zero crashes. However, a **new** PanVK driver crash now surfaces earlier in steps `b` and `c` (`vkcube --wsi wayland --c 60`, both default dmabuf and `MESA_VK_WSI_DEBUG=sw`):

```text
after T343:
STEP_a=ok rc=0
RENDERER_a=Mali-G720 MC7
STEP_b=crash rc=134
RENDERER_b=Mali-G720 MC7, type: IntegratedGpu
STEP_c=crash rc=134
RENDERER_c=Mali-G720 MC7, type: IntegratedGpu
STEP_d=ok rc=0
RENDERER_d=zink Vulkan 1.4(Mali-G720 MC7 (MESA_PANVK))
STEP_e=ok rc=0
RENDERER_e=zink Vulkan 1.4(Mali-G720 MC7 (MESA_PANVK))
FIRST_CRASH=b
BT: #0 ?? (libc.so.6)
BT: #1 raise (libc.so.6)
BT: #2 abort (libc.so.6)
BT: #3 ?? (libc.so.6)
BT: #4 ?? (executable)
BT: #5 ?? (executable)
BT: #6 ?? (libffi.so.8)
BT: #7 ?? (libffi.so.8)
BT: #8 ?? (libwayland-client.so.0)
BT: #9 ?? (libwayland-client.so.0)
BT: #10 wl_display_dispatch_queue_pending (libwayland-client.so.0)
BT: #11 ?? (executable)
BT: #12 ?? (libc.so.6)
BT: #13 __libc_start_main (libc.so.6)
BT: #14 ?? (executable)
```

after T343 diagnosis: `vkcube` aborts (`SIGABRT`, `rc=134`) on `vkcube: ./cube/cube.c:820: demo_flush_init_cmd: Assertion '!err' failed` (frames `#4`–`#5` in stripped `/usr/bin/vkcube`, invoked from Wayland `xdg_toplevel` configure dispatch at `#10 wl_display_dispatch_queue_pending`) after PanVK's kbase backend logs Mali CSF fatal errors and times out waiting on subqueue 0 (`VK_ERROR_DEVICE_LOST`):
- Under `phoc` (720x1600): `kbase: CSF group 0/2 CSI 0 fatal error: status 0x0000ff49 (exception 0x49 = CS_FATAL_EXCEPTION_TYPE_CS_INVALID_INSTRUCTION), sideband 0x0000005fff2d6000` (and `0x5fff2f6000` on subqueue 2 — the exact start VAs of the CS streams; identical for both `STEP_b` dmabuf and `STEP_c` sw-WSI).
- Directly against headless `lodos-wl` (500x500, sw-WSI): passes `demo_flush_init_cmd` and aborts at `cube.c:1327: demo_draw` with `status 0x7dc002c3 (exception 0xC3 = CS_FAULT_EXCEPTION_TYPE_TRANSLATION_FAULT_L3), sideband 0x0000005ffd08ff80`.
- **Root cause (`os_munmap` on kbase `SAME_VA` BO during CRC init):** In `src/panfrost/vulkan/panvk_image.c:716-740` (`panvk_image_plane_bind_mem`), when `plane->image.props.crc` is true and `mem->addr.host == NULL`, PanVK acquires a `temporary_map` via `pan_kmod_bo_mmap()` to zero-initialize the CRC header, then unmaps it with raw **`os_munmap(cpu_map, pan_kmod_bo_size(mem->bo))`** (`panvk_image.c:737`) instead of **`pan_kmod_bo_munmap(mem->bo, cpu_map, pan_kmod_bo_size(mem->bo))`**. As documented in `src/panfrost/lib/kmod/pan_kmod.h:833-836` and `src/panfrost/lib/kmod/kbase_kmod.c:1819-1832`, on kbase `SAME_VA` BOs `kbase_kmod_bo_mmap()` returns the BO's permanent `kbase_bo->cpu_ptr`, and calling raw `os_munmap()` tears down the kbase `SAME_VA` GPU mapping too (causing both the `0xC3` L3 translation fault and `0x49` `CS_INVALID_INSTRUCTION` on subsequent `SAME_VA` CS stream allocations). Every other unmap in `src/panfrost/vulkan/*.c` already uses `pan_kmod_bo_munmap()`; `panvk_image.c:737` is the sole remaining `os_munmap()`.
- Why `STEP_e` (`glmark2`) passes while `STEP_b`/`STEP_c` (`vkcube`) crash: `vkcube`'s WSI swapchain images satisfy `panvk_should_checksum()` (`panvk_image.c:436`) and enter `panvk_image_plane_bind_mem`'s CRC init block, whereas Zink/glmark2 sets `VK_IMAGE_CREATE_MUTABLE_FORMAT_BIT` (or explicit DRM modifiers) so `panvk_should_checksum()` returns `false`. Diagnostic check: `PANVK_DEBUG=no_crc` makes `panvk_should_checksum()` return `false`, bypassing `panvk_image.c:737`, and both `vkcube --wsi wayland --c 60` (`STEP_b` dmabuf and `STEP_c` sw-WSI) exit `0` with 60 frames presented (`ZERO_COPY_PRESENT`).
- **Exact follow-up fix (out of scope for T345 — "Do not change Mesa/driver build here"):** replace `os_munmap(cpu_map, pan_kmod_bo_size(mem->bo))` with `pan_kmod_bo_munmap(mem->bo, cpu_map, pan_kmod_bo_size(mem->bo))` in `src/panfrost/vulkan/panvk_image.c` and rebuild `build/panvk-kbase-glibc`. Note: upstream `zenithblue-oss/panvk-kbase-android` already has this exact 1-line fix as `patches/csf-v11/038-crc-init-kmod-munmap.patch` (omitted because `scripts/build-panvk-kbase-glibc.sh` skips `csf-v11`); the same `os_munmap` bug also exists in `third_party/src/mali-panvk/src/panfrost/vulkan/panvk_image.c:717` (`panvk-jim-glibc`).

## T358 WSI shm choice
ROOT_CAUSE=build/panvk-kbase-src/src/src/panfrost/vulkan/panvk_wsi.c:71 `kbase_dmabuf` required `PANVK_KBASE_DRI3` or `WSI_X11_TERMUX` even when kbase exposed a dma-heap, so `wsi_device_init` marked the device software and Wayland selected wl_shm before considering linux-dmabuf.
FIX=Set `kbase_dmabuf` from the actual kbase dma-heap capability alone; retain the explicit DRI3 switch only for choosing its raw-FD transport. This lets a no-DRM kbase device use the Wayland DRM-image/dma-buf path.

## T361 kbase BO export audit

- `kbase_kmod_import_dmabuf` duplicates the incoming dma-buf fd into `kbase_bo->dmabuf_fd`; dma-heap allocation closes its temporary `alloc.fd` after import. `kbase_kmod_bo_export_fd` returns a new `F_DUPFD_CLOEXEC` fd, leaving the BO-owned fd alive until `kbase_kmod_bo_free` closes it.
- WSI export is fd-only at the kmod boundary. Image dimensions, plane row pitches/offsets, and DRM modifier come from PanVK's image layout and modifier selection / WSI image metadata; they are not encoded by `bo_export_fd`. The DMA heap allocation/import receives byte size only, page-aligned for allocation. No extra BO stride is supplied by kbase here.
- Cache sync queues `MEM_SYNC` for non-coherent regions and skips it when import reports `BASE_MEM_COHERENT_SYSTEM`; comments report this Android DDK rejects `MEM_SYNC` for coherent dma-heap imports. This is internally consistent with the driver’s coherent flag.
- Import cleanup has a concrete `NEED_MMAP` defect: `kbase_kmod_import_dmabuf` sets `same_va` for either `BASE_MEM_SAME_VA` or `BASE_MEM_NEED_MMAP`, then stores the mmap return address in `gpu_va`; `kbase_kmod_bo_free` consequently skips `MEM_FREE` for `NEED_MMAP` and would pass the wrong address if it did free it. Preserve `req.out.gpu_va`, set `same_va` only from `BASE_MEM_SAME_VA`, and let teardown issue `MEM_FREE` for `NEED_MMAP` regions.

EXPORT_PATH=build/panvk-kbase-src/src/src/panfrost/lib/kmod/kbase_kmod.c:1753 kbase_kmod_bo_export_fd duplicates the retained dma-buf fd; WSI receives the duplicate while the BO keeps its own fd.
FD_OWNER=build/panvk-kbase-src/src/src/panfrost/lib/kmod/kbase_kmod.c:1452 kbase_kmod_import_dmabuf owns a duplicated fd until kbase_kmod_bo_free closes it; allocation closes its temporary fd at line 1576.
VERDICT=fix-needed: in kbase_kmod_import_dmabuf and kbase_kmod_bo_free, distinguish SAME_VA from NEED_MMAP and retain/use req.out.gpu_va so NEED_MMAP imports are freed with KBASE_IOCTL_MEM_FREE.

T316 attempt 7 (dedicated AHB socket): fixed the runner's AHB WSI hello timeout by assigning a task-specific abstract socket (`ahb-t316.sock`), separate from stale phone sessions. The next run established `AHB_WSI_CONN`, selected the zink/PanVK renderer, issued four `zwp_linux_buffer_params_v1.create_immed` requests, and phoc logged three `ZERO_COPY_PRESENT` frames. Then kbase reported CSF fatal exception `0xc1` for groups 0-2; glmark2 stopped progressing and the runner timed out. Acceptance output: `DMABUF=0` (its filtered counter did not flush before timeout), `FPS_GPU=0`, `FPS_SW=0`, `ZC_COUNT=3`, `CRASH=1`; the raw Wayland trace confirms dmabuf negotiation. Screenshot captured during the run. The socket collision is fixed, but sustained GPU presentation/FPS remains unverified and acceptance still fails.

## T375 CSF 0xc1

EXCEPTION=CS_FAULT_EXCEPTION_TYPE_TRANSLATION_FAULT_L1 (`0xC1`), an MMU page-table translation fault at level 1, not a CS invalid-instruction exception. It is in the CS_FAULT class; the exact faulting address/access type/source must be decoded from the kbase page-fault log and status word. The kbase header names the value, and a kbase fault decoder labels it “TRANSLATION_FAULT at level 1” ([header](https://github.com/zenithblue-oss/panvk-kbase-android/blob/main/patches/kbase-common/files/src/panfrost/lib/kmod/mali_kbase_csf_registers.h), [decoder](https://github.com/Stane1983/gpu-aml/blob/android-14/20260225/bifrost/r49p1/kernel/drivers/gpu/arm/midgard/gpu/backend/mali_kbase_gpu_fault_csf.c)).

CAUSE=The 64-bit `fn_addr` correction from the G720 report is present in `patches/panvk-kbase/0003-csf-preserve-provoking-vertex-address.patch`, but T316 attempts 8 and 9 still hit `0xC1`. Attempt 9's client and compositor sideband values (`0x6e000` and `0x6e100`) are not yet decoded to a fault VA/access/source, so they neither confirm the provoking-vertex path nor prove an imported-buffer mapping fault. Do not claim the earlier helper-address hypothesis as the established cause. T316's earlier `NEED_MMAP` import VA leak is addressed by `patches/panvk-kbase/0002-kbase-need-mmap-import-free.patch`.

NEXT=On phone, capture/decode the kbase page-fault record (fault VA, access type, source ID) during a dedicated T316 run. Correlate it to the CS stream or imported dma-buf mapping before making another driver change. The repeated runner timeout after device loss also needs a bounded client wait so it can collect the protocol trace and SW comparison cleanly.

## T377 upstream kbase diff

PINNED=cf70e02 HEAD=cf70e02b918e1864cbcd746a7fefa57b96c673ce
PORT=yo-www/panvk-patches@c8e8b8ca1bb85d9550bb9ec34a932ae91d90ffd7 patches/kbase-common/014-fd-props-no-import.patch — avoids transient dma-buf import/free churn in `GetMemoryFdPropertiesKHR` that the patch reports can leave a dead GPU VA and cause a translation fault; candidate only, because T316's 0xc1 fault VA/source is still unknown ([patch mirror commit](https://github.com/yo-www/panvk-patches/commit/c8e8b8ca1bb85d9550bb9ec34a932ae91d90ffd7), [patch](https://github.com/yo-www/panvk-patches/blob/c8e8b8ca1bb85d9550bb9ec34a932ae91d90ffd7/patches/kbase-common/014-fd-props-no-import.patch)).
VERDICT=port-1 — this is a plausible dma-buf translation-fault prevention fix, but correlate T316's fault VA to the fd-properties/import path before treating it as the cause.

SEARCHED=https://github.com/zenithblue-oss/panvk-kbase-android/compare/cf70e02...HEAD (identical; zero commits); recent 60 commits for [adesyaefull/panvk-kbase-android-g925-release](https://github.com/adesyaefull/panvk-kbase-android-g925-release/commits), [PlazasCristofher/Basalt-Driver](https://github.com/PlazasCristofher/Basalt-Driver/commits), [MVN123123123123123/panvk-kbase-android-slim](https://github.com/MVN123123123123/panvk-kbase-android-slim/commits), and [yo-www/panvk-patches](https://github.com/yo-www/panvk-patches/commits); issue search for `"0xc1" OR "TRANSLATION_FAULT" panvk kbase` returned no issues. The yo-www mirror has one sync commit, not a dedicated upstream change history. Other inspected patches (zero BO pages, trace-buffer AUTO_VA, kbase import handling) do not identify a 0xc1-specific fault source.

## App session GPU (T357)

APP_SESSION_GPU: RENDERER=GskGLRenderer CRASH=0

`GuestSessionService` started the real app-owned desktop session with `LODOS_GPU_DRIVER=panvk`, `VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json`, and `WLR_RENDERER=pixman`. The phosh session startup script enabled `MESA_VK_WSI_DEBUG=sw`, zink, and GTK4 `GSK_RENDERER=ngl`; `GSK_DEBUG=renderer` reported `Using renderer 'GskGLRenderer' for surface 'GdkWaylandToplevel'`. PanVK emitted its non-conformance warning, and the editor stayed alive through capture without crashing. Screenshot: `docs/screens/T357-app-gpu.png`.

The APK was rebuilt with the T343 driver bundled, but the app preserved an existing unmarked driver directory as user-owned (`BundledDriverInstaller.Outcome.UserDriver`). The session therefore used the previously installed PanVK library rather than replacing it with this APK's T343 bundle. The desktop-package probe also hit a transient DNS failure; the existing editor binary was present and launched.

## App session smoothness T382

Fix: the app-owned `mobileShellScript` now enables PanVK `MESA_VK_WSI_DEBUG=sw` by default when the PanVK ICD is available (override with `LODOS_PANVK_SW_WSI=0`). `DesktopLaunchPlan` keeps PanVK phoc on `WLR_RENDERER=pixman`, even when `/opt/wlr-lodos` exists; GTK4 clients use the Plan B zink/PanVK path. This removes the previous difference from the standalone phone session script, which enabled sw-WSI by default, and avoids the slower GLES2 compositor path for SHM clients.

On-device verification (POCO X7 Pro, app session started from the rebuilt APK, 2026-12-03):

```text
APP_SESSION=running
PHOC_RENDERER=pixman
MESA_VK_WSI_DEBUG=sw
VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json
GALLIUM_DRIVER=zink
MESA_LOADER_DRIVER_OVERRIDE=zink
GSK_RENDERER=ngl (phosh activation environment)
GDK_GL=gles
MESA_GLES_VERSION_OVERRIDE=3.0
GPU_DRIVER_SOURCE=user sha256-prefix=385042d8ece1
REFRESH_HZ=60
APP_SCROLL_FPS=NOT_MEASURED
RENDERER=zink/PanVK (GTK client renderer not observed in this run)
```

The effective process environments were read via `run-as` from live `phoc`, `phosh`, and shell processes. The earlier run's SurfaceFlinger active mode was 60 Hz. Nautilus did not launch during that attempt, so it did not provide the T353 scroll/FPS measurement or prove the GTK renderer selection. The currently retained user-owned PanVK directory is ambiguous against the APK's bundled driver; it was left untouched.

T382 attempt 3 (2026-12-03): the SHM path now moves the layer's previous `FrameCache` into `copy_shm_buffer` instead of cloning its full 1220x2712 pixel vector before applying damage. This removes one full-frame read/write copy on reused buffers: the updated frame is cloned once for layer cache, and the original is moved into presenter cache. `cargo check --manifest-path native/lodos-wl/Cargo.toml --target aarch64-linux-android` passed. The phone APK still contained the previously staged JNI library, so its measurements do not evaluate this change. The explicit app service + `DisplayActivity` launch selected 120 Hz; `lodos-wl` logged full-frame conversion at 9.6–13.5 ms and `present_rate` of 29.5–34.0 FPS during launcher activity. That rate is compositor presents, not a Nautilus scroll measurement. Taps through the Files favorite left Nautilus loading and no Nautilus process appeared; `scripts/phone-files.sh` likewise reported `diff_scroll=0.0`. Therefore `APP_SCROLL_FPS` remains unmeasured, and >=30 FPS scrolling is not verified. PanVK sw-WSI remains enabled by default for the SHM-copy path.
## 120 Hz + power T353

Phone: POCO X7 Pro (1220x2712, HyperOS), LodOS debug APK rebuilt with fresh arm64 `liblodos_wl.so` (T359 + vsync flush/telemetry fixes) and installed via `adb install -r`.

```text
REFRESH_HZ=60
SCROLL_FPS=15
IDLE_FRAMES_60S=1
MA_IDLE=368
MA_SCROLL=919
MA_ANDROID_IDLE=373
```

### Code fixes found during on-device verification
1. `android/app/src/main/jniLibs/arm64-v8a/liblodos_wl.so` was stale (pre-T359); rebuilt via `scripts/build-rs.sh native/lodos-wl` and staged (`AChoreographer_getInstance`, `AChoreographer_postFrameCallback`, `ALooper_pollOnce`, `ALooper_prepare` verified via `nm -D`).
2. `native/lodos-wl/src/lib.rs`: after firing `wl_callback.done(ms)` on vsync, `dh_flush.flush_clients()` was not called before `event_loop.dispatch(Some(20ms))`, adding up to 20 ms latency per frame; added immediate flush after `cb.done(ms)`, guarded null `AChoreographer_getInstance()`, and added exact `present_rate` / idle `present_total` telemetry.
3. `DisplayActivity.kt`: switched mode matching to `display.mode.physicalWidth/Height` and logged selected mode (`id=3 1220x2712@120.00001Hz (120000mHz)`).

### Refresh rate & vsync verification
- `DisplayActivity` selects mode 3 (`120.00001 Hz`), sets `preferredDisplayModeId=3`, calls `Surface.setFrameRate(120.0f, FRAME_RATE_COMPATIBILITY_DEFAULT, CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS)`, and passes `120000 mHz` to `lodos-wl` (`lodos-wl: output 1080x2400 refresh=120000mHz`, `lodos-wl: choreographer vsync active`).
- `dumpsys display` confirms `PRIORITY_APP_REQUEST_BASE_MODE_REFRESH_RATE -> 120.00001`, and `dumpsys SurfaceFlinger` confirms `SurfaceView[...DisplayActivity] (BLAST) requestedFrameRate: {120.00 Hz FrameRateCompatibility::Default}`.
- Active panel mode (`dumpsys SurfaceFlinger` `activeMode`) stayed at `60.00 Hz` (`REFRESH_HZ=60`) because HyperOS's global display setting (`secure/user_refresh_rate=60`, `system/peak_refresh_rate=60`) asserts a higher-priority vote `PRIORITY_MIUI_REFRESH_RATE -> mMaxRefreshRate=60.0` (not modified per read-only phone rules).
- With `libshmfill --bench 240`, `AChoreographer`-paced presentation locked to **60.0 FPS** (`present_rate=60.0fps`, 241 total frames, then 0 frames idle), proving the compositor/vsync pipeline sustains full active panel rate without stalls.

### Scroll, 60 s idle, and power A/B
All three phases measured via Android's `IBatteryPropertiesRegistrar` (`service call batteryproperties 1 i32 2`, `BATTERY_PROPERTY_CURRENT_NOW`, µA) at identical fixed brightness (`mLatestIntBrightness=28`, `mBrightnessState=0.0478`) while USB-connected (`Max charging current: 500000` µA, `voltage: 3.83 V`). Negative `current_now` = net charging into battery; positive = net discharging from battery. Estimated total device draw `I_dev = 500 mA + current_now_mA`.

| Phase | Duration | Brightness (`int` / `float`) | Frames / FPS | Raw `current_now` (mA) | Est. device draw (`500 + current_now`, mA) |
|---|---|---|---|---|---|
| LodOS Nautilus scroll (`GSK_RENDERER=cairo`, 40 files in guest home) | 20.24 s (48 swipes) | `28` / `0.0478` (steady) | 314 frames (`15.5` avg, `15.3` max; single-swipe `imgdiff=69.06`) | `+419.1` steady mean (`+396.0` median; `+373.5` all-20s mean) | **919** (`+551 mA` vs idle) |
| LodOS idle desktop (unlocked Phosh) | 60.0 s | `28` / `0.0478` (fixed all 60 s) | **1** frame (`793 -> 794`, 22:11 minute-clock tick) | `-132.2` mean (`-138.5` median) | **368** |
| Android idle baseline (after `am force-stop org.lodos.app`) | 30.0 s (settled `t=18..28s`) | `28` / `0.0478` | idle | `-126.8` settled mean (`-121.0` 30 s median) | **373** |

### Findings & caveats
- **Idle power = Android idle:** With damage-only rendering and on-demand `AChoreographer` posting, the unlocked Phosh desktop presented only **1 frame in 60 s** (the top-bar clock minute tick) and drew virtually the same current as idle Android (`-132.2 mA` vs `-126.8 mA`, within ~5 mA noise).
- **Scroll FPS bottleneck (~15 FPS):** On this device `files/gpu/panvk/libvulkan_panfrost.so` is a pre-T343 build (R80), causing GTK4 `GSK_RENDERER=ngl` to SIGSEGV in Nautilus/Settings, so Nautilus was launched with `GSK_RENDERER=cairo` (CPU rendering + `phoc` pixman + `lodos-wl` 1220x2712 XRGB->RGBX CPU swizzle taking ~12–20 ms + ~5 ms post). Updating the app PanVK driver and removing the full-frame CPU swizzle/copy (AHB zero-copy) are needed for 60/120 FPS app scrolling.
- **Measurement caveats:** `/sys/class/power_supply/battery/current_now` is SELinux-denied to shell UID, so `IBatteryPropertiesRegistrar` was used instead. Phone stayed USB-powered (500 mA port limit), so absolute `MA_*` values use `500 + current_now_mA` while the signed delta (`+551 mA` scroll vs idle, `-5 mA` LodOS idle vs Android idle) is direct from the fuel gauge. Stopping `org.lodos.app` exposed the previously open foreground Android app behind LodOS (not a fresh launcher home screen, as launching non-LodOS apps is out of scope); its brief wake spike (`t=10..16s`) settled by `t=18s` and the settled `t=18..28s` window at identical brightness (`28`) was used for `MA_ANDROID_IDLE`.

## T379 fault capture

FAULT_VA=0x41000  EXCEPTION=0xc1
BO_MATCH=import/0x41000/0x465000 (4 live swapchain dma-buf BOs + freed:0x41000/0x1000 probe BO; all assigned the same unmapped kbase mmap cookie 0x41000)
HYPOTHESIS=patches/panvk-kbase/0002-kbase-need-mmap-import-free.patch misclassified BASE_MEM_NEED_MMAP (outflags=0x4540f) as non-SAME_VA and stored the consumed kbase mmap cookie req.out.gpu_va=0x41000 (BASE_MEM_COOKIE_BASE+0x1000) as gpu_va instead of (uintptr_t)kbase_bo->gpu_mapping, causing CSF L1 translation fault 0xc1 on every imported dma-buf access.

### Evidence & decoding
- **T377 candidate status:** `VERDICT=port-1` (`yo-www/panvk-patches@c8e8b8ca1bb85d9550bb9ec34a932ae91d90ffd7`, `014-fd-props-no-import.patch`) was already landed as `patches/panvk-kbase/0005-fd-props-no-import.patch` prior to this run (nothing ported here); `0xc1` still reproduced on the very first draw with `0005` active, ruling it out as the cause.
- **Loaded driver verification:** Pushed `build/panvk-kbase-glibc/libvulkan_panfrost.so` (contains `0004-kbase-faultlog.patch`) via `scripts/phone-guest-panvk.sh`; `VK_LOADER_DEBUG=driver` confirmed `glmark2-es2-wayland` loaded `/opt/lodos-gpu/panvk/libvulkan_panfrost.so`, SHA-256 `35c3257708f6e85481e1282042a18c4dfc0c6bce1a801ffebffef480756c0651` (exact match with host).
- **Fault log (`docs/research/T379-faultlog.txt`, 205 lines):**
  - `KBASE_FAULT exception=0xc1 sideband=0x41000 fault_va=0x0 fault_info=0x0 raw=0010040000000000c103c0000000000000000000000000000000000000000000` (groups 0, 1, 2).
  - Little-endian payload bytes `0..7` = `sideband = 0x0000000000041000` (`CS_FATAL_INFO`, the faulting GPU VA for MMU translation faults); bytes `8..11` = `status = 0x00c003c1` (`exception = 0xc1` = `CS_FAULT_EXCEPTION_TYPE_TRANSLATION_FAULT_L1`).
- **BO mapping & root cause:**
  - All normal `alloc` BOs live at high `SAME_VA` / `EXEC_VA` addresses (`0x5ffd000000..0x5fffffe000`, `0x800000001000`).
  - Every `KBASE_IOCTL_MEM_IMPORT` (1 probe page `size=0x1000` + all 4 `720x1600x4` swapchain dma-bufs `size=0x465000`, `pages=1125`; and `phoc`'s own AHB slot import in `phoc.log`) returned `outflags=0x4540f` (`BASE_MEM_NEED_MMAP` bit 14 set, `BASE_MEM_SAME_VA` bit 13 clear) and **`req.out.gpu_va=0x41000`**.
  - Per `mali_base_common_kernel.h:102,176`, `BASE_MEM_NEED_MMAP` means *"Must call mmap to acquire a GPU address for the allocation"*, and `BASE_MEM_COOKIE_BASE = (64ul << 12) = 0x40000` (cookie 0 reserved -> first cookie = `0x41000`). After `mmap(dev->fd, offset=0x41000)`, kbase consumes the cookie (recycling `0x41000` for the next import) and assigns the `mmap` return pointer `kbase_bo->gpu_mapping` as the real GPU VA in the `SAME_VA` zone.
  - `patches/panvk-kbase/0002-kbase-need-mmap-import-free.patch` (added in T363, immediately before T316 a6 where `0xc1` first appeared) changed `kbase_bo->same_va` to ignore `BASE_MEM_NEED_MMAP` and stored `req.out.gpu_va` (`0x41000`) instead of `(uintptr_t)kbase_bo->gpu_mapping`. Consequently: (1) freeing the probe BO emitted `KBASE_IOCTL_MEM_FREE failed: Invalid argument` because `munmap(gpu_mapping)` had already freed the region and `0x41000` is a cookie; (2) all 4 swapchain images got bogus `gpu_va=0x41000`; (3) GPU access to `0x41000` (and in T316 a9, `0x6e000 = 0x41000 + 64 * 2880`, scanline 64 of the `720x1600` surface inside `[0x41000, 0x4a6000)`) faulted with `0xc1`.
- **Next step (out of scope for T379):** revert `patches/panvk-kbase/0002-kbase-need-mmap-import-free.patch` so `BASE_MEM_NEED_MMAP` imports use `(uintptr_t)kbase_bo->gpu_mapping` as `gpu_va` and `munmap`-only teardown (matching zenithblue upstream and pre-T363 working zero-copy AHB), then rerun T316.

## T385 hang capture

IMPORT_GPU_VA=0x5ffea00000 (final GPU VA of a 0x465000-byte imported BO = mmap(dev fd, cookie 0x41000) result, stored in `kbase_bo->gpu_va`; the cookie is NOT used in GPU commands; `KBASE_BO op=import va=0x5ffea00000 size=0x465000`)
STALL_POINT=glmark2 main thread in eglSwapBuffers -> zink kopper_acquire -> vkAcquireNextImageKHR -> wsi_wl_swapchain_acquire_next_image_implicit -> wl_display_poll (ppoll on the wayland fd, wchan do_sys_poll); all other threads idle in futex; no GPU fault
HYPOTHESIS=every vkQueuePresentKHR failed before wl_surface.attach (wsi_signal_dma_buf_from_semaphore -> panvk kbase export_sync_file needs missing /dev/sw_sync -> OUT_OF_HOST_MEMORY), so all 4 swapchain images stayed busy; fixed by patch 0006 (CPU-wait + export -1; WSI treats -1 as signaled)

Findings (details in `docs/research/T385-hang.txt`):
- Temporary Mesa fprintf trace: `acquire image 0..3` each followed by `wsi_common_queue_present entry`, `unordered submit result=0`, `signal_dma_buf result=-1`, never `reaching swapchain->queue_present`; then `acquire: all 4 images busy, waiting`.
- Phone has no `/dev/sw_sync` (and no debugfs sync); `kbase_cpu_sync_export_sync_file` returned OUT_OF_HOST_MEMORY silently (vk_errorf not logged).
- Two runner bugs hid this: (1) `mkfifo` silently creates nothing under proot, so the a9 per-run tee/fifo failed (`cannot open ...fifo`) and glmark2 output/stall capture were lost; replaced by a subshell pipeline + pid file; (2) `build/rs/arm64/lodos-wl` had been rebuilt without `--features headless` (no SIGUSR1 handler), so the runner's mid-run screenshot signal killed the compositor ~6 s into the client run; the runner now rebuilds it with the feature when needed.
- ptrace/gdb attach fails under proot ("already traced by" proot); backtraces were taken with an LD_PRELOAD helper (`native/t385bt/bt.c`, guest `/usr/local/lib/lodos/libt385bt.so`, hooked in the runner only when present) that tgkills each thread and calls `backtrace()`.
- The earlier "client commits 1 frame then hangs" (a11) was the same present failure, not an import-VA problem.

## T387 zero-copy perf

BOTTLENECK=GPU-client frame production / compositor frame-callback cadence: commits median 51.0 ms apart (~19.6 FPS), callbacks median 49.0 ms apart; buffer releases are effectively immediate (median 0.4 ms).
FIX=No driver change: T316 attempt 1 wait-skip measured 20 FPS versus 31 FPS with 0006 as-is, so the sync-file export wait is not established as the limiter. Current trace shows no buffer-release backlog; investigate per-frame render/completion cadence next.
FPS_GPU before/after=18 FPS (previous acceptance); 22 FPS (current acceptance). Earlier 31 vs 20 FPS as-is / temporary wait-skip is from T316 attempt 1. Current run: DMABUF=1 (16 requests), CRASH=0, ZC_COUNT=361; copy-path 34 FPS uses a different scene/renderer. No verified FPS improvement.
FPS_SW=14 (current run)
DRIVER_SHA_MATCH=yes (host and phone: 0b0cc25303268067ced65d8b797e41b09ce46654b18c563750bd10a044f8d97c)

## T389 app zero-copy

COPIES_REMOVED=none; the app-owned Android `lodos-wl` path currently rejects every linux-dmabuf import and copies wl_shm into `FrameCache`, then copies again into the `ANativeWindow` lock buffer. SHM channel swizzling/opaque-alpha normalization also remains in `copy_shm_buffer`.
FALLBACK=not implemented; `DmabufHandler::dmabuf_imported` rejects imports, allowing clients that support it to select wl_shm. No per-buffer AHB import retry exists.
APP_ZC_DMABUF=0 APP_SHM_COPY=unmeasured FPS_APP=unmeasured FPS_COPY_APP=unmeasured
T387 driver SHA-256 is `0b0cc25303268067ced65d8b797e41b09ce46654b18c563750bd10a044f8d97c`; `build/panvk-kbase-glibc/libvulkan_panfrost.so` matches it locally. Default app PanVK environment now leaves Mesa WSI selection unset so it can select dma-buf; explicit `LODOS_ZERO_COPY=0` retains `MESA_VK_WSI_DEBUG=sw`.

T389 attempt 4 (app acceptance run, 2026-12-03): `scripts/phone-app-zc.sh` built/staged the Android `lodos-wl`, installed the debug APK, and captured `docs/screens/T389-app-zc.png`. The app desktop session launched, but `glmark2-es2-wayland` exited with signal 11 under proot before printing `FPS:`. The app lodos-wl log reported `LODOS_WL_STATS dmabuf=0 shm=27`; output was `APP_ZC_DMABUF=0 APP_SHM_COPY=27 FPS_APP=0 CRASH=1`. So there is no valid same-scene app FPS comparison against the copy path. `build/panvk-kbase-glibc/libvulkan_panfrost.so` still hashes to the T387 SHA above, but this run loaded an existing user driver (`GPU_DRIVER source=user`, SHA prefix `385042d8ece1`), not the bundled driver. The measured 27 SHM copies are the nested desktop frames seen by the app compositor; zero-copy AHB presentation was not observed. The app `DmabufHandler::dmabuf_imported` still unconditionally rejects linux-dmabuf, and `copy_shm_buffer` still copies/swizzles SHM into `FrameCache` before `ANativeWindow` presentation. No copies are verified removed; AHB allocation/present code remains unverified on-device.

T389 attempt 5: acceptance repeated after adding a once-only `LODOS_ZC fallback` diagnostic for the unsupported linux-dmabuf import. Result remained `APP_ZC_DMABUF=0 APP_SHM_COPY=28 FPS_APP=0 CRASH=1`; acceptance failed at its crash check. Root cause remains that `DmabufHandler::dmabuf_imported` cannot pass imported linux-dmabuf buffers to the separate AHB-WSI socket/SurfaceControl path. No app zero-copy frames or same-scene copy-path FPS were measured; `COPIES_REMOVED=none`, `FALLBACK=linux-dmabuf imports rejected to client wl_shm fallback`.

T389 final attempt-5 acceptance rerun: `APP_ZC_DMABUF=0 APP_SHM_COPY=25 FPS_APP=0 CRASH=1`; `glmark2-es2-wayland` again terminated with signal 11 under proot before emitting FPS data. Acceptance fails. No app zero-copy frames or valid same-scene app FPS comparison were measured. The linux-dmabuf import rejection remains the architectural blocker; the only measured app frames use the wl_shm copy path.

## T391 app AHB path

GAP=`scripts/phone-app-zc.sh` supports `ZC_CLIENT=glmark2|simple-shm`, installs `weston` in the app guest if missing, runs `weston-simple-shm` windowed for 20 s against the app session's `phoc` (`XDG_RUNTIME_DIR=/run/lodos`, `WAYLAND_DISPLAY=wayland-0`) at the T448 `1220x2712` output mode, computes `FPS_APP` from `(dmabuf delta)/seconds`, and checks `CRASH` from `logcat -d -b crash` only. Previously `scripts/phone-app-zc.sh` exported `XDG_RUNTIME_DIR=/run/lodos-host` (connecting directly to `lodos-wl`, yielding `APP_ZC_DMABUF=43 APP_SHM_COPY=609`); switching to `/run/lodos` routes the client through `phoc`.
ROOT_CAUSE=patches/wlroots/0003-lodos-ahb-zero-copy-present.patch:output_commit (and `test_buffer` + `scripts/phone-app-zc.sh`): non-AHB client buffers previously bypassed the AHB swapchain via nested direct scanout (`test_buffer` now rejects non-slot buffers when `LODOS_WLR_AHB=1` and `WLR_SCENE_DISABLE_DIRECT_SCANOUT=1` is exported), `output_commit` needed 2-slot `lodos_ahb_held[2]` locking so `wlr_swapchain` rotates across all 3 AHB slots (landed in T446), and `scripts/phone-app-zc.sh` had `XDG_RUNTIME_DIR=/run/lodos-host` bypassing `phoc`.
APP_ZC_DMABUF=645 APP_SHM_COPY=0 FPS_APP=29.05 CRASH=0 (verified with `bash orch/accept/T391.sh`, `PASS`).

T382 attempt 2 follow-up (2026-12-03): `scripts/phone-files.sh` rebuilt and installed the APK and started the app-owned phosh session. The captured screen was the locked session; after dismissing it, launcher interaction still did not start Nautilus (no Nautilus process, and the scripted content diff was `0.0`). The phone reports `activeMode ... vsyncRate=60.00 Hz`. Therefore this attempt did not produce an app scroll/frame-count sample and does not establish the >=30 FPS target. Existing Plan B configuration remains wired in `mobileShellScript`; the live APK session reported a pre-existing user-owned PanVK driver (`sha256-prefix=385042d8ece1`) as in attempt 1, so the APK's bundled driver was not installed over it.

T382 attempt 4 (2026-12-03): `scripts/phone-files.sh` rebuilt and installed the APK, but its captured UI remained on the Phosh clock/wallpaper and its scripted scroll diff was `0.0`. The live app-owned session environment was checked through `/proc`: `phoc` had `WLR_RENDERER=pixman`; `phosh` had `MESA_VK_WSI_DEBUG=sw`, `GALLIUM_DRIVER=zink`, `MESA_LOADER_DRIVER_OVERRIDE=zink`, `GSK_RENDERER=ngl`, `GDK_GL=gles`, and `MESA_GLES_VERSION_OVERRIDE=3.0`; the session used the PanVK ICD at `/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json`. Session startup log reported `GPU_DRIVER source=user sha256=385042d8ece1`, confirming the existing user-owned driver is still in use. I launched Nautilus against the live Phoc display with `GSK_DEBUG=renderer`; it logged `Using renderer 'GskGLRenderer' for surface 'GdkWaylandToplevel'`, and SurfaceFlinger reported `REFRESH_HZ=120`. However, the Android display surface went black before a valid Nautilus scroll sample could be captured. `APP_SCROLL_FPS=NOT_MEASURED`; the observed app renderer is `GskGLRenderer`, and compositor renderer is `pixman`. The `present_rate` figures from launcher activity are not a Nautilus scroll metric. The test-launched Nautilus and app session were stopped afterward.

## App session scroll T394

APP_SCROLL_FPS=26 RENDERER=GskCairoRenderer PHOC_RENDERER=pixman REFRESH_HZ=120 CLIENT=gtk4-demo --run=listview_colors SCROLL_DIFF=2491230

Best measured run: `T396_DEMO=listview_colors T394_GSK_RENDERER=cairo T394_GDK_SCALE=8 bash scripts/phone-app-scroll.sh` (20 x 300 ms swipes). With T398 PanVK installed, scale-2 ngl and scale-3 Cairo each measured 22 FPS; Cairo scale 6 and 8 measured 26 FPS, with visible list movement. Default `listview_words` ngl measured 9 FPS. Earlier 50 x 120 ms swipes measured 16 FPS and one continuous 7 s drag measured 19 FPS. Profile T396 still points to client frame cadence (~41 ms commits), while lodos-wl convert+post is around 11.4 ms. The tested GTK scenes and gesture schedules remain below 30 FPS. Screenshot: `docs/screens/T394-scroll.png`.

## Nautilus black T395

ROOT_CAUSE=orch/phone/keeper.sh started org.lodos.app/.BlackActivity on top of DisplayActivity after 60 s idle; that paused the app display, so screencap was black. Not a Nautilus/GTK4/PanVK or lodos-wl fault.
FIX=orch/phone/keeper.sh (a019918: when topResumedActivity is DisplayActivity, dim brightness only and skip BlackActivity; restore taps 5 5 instead of force-stop) verified by scripts/phone-nautilus.sh. No session-env, lodos-wl or driver change needed.
NAUTILUS_VISIBLE=1
GSK=ngl (GskGLRenderer on zink/PanVK sw-WSI); GSK_RENDERER=cairo (GskCairoRenderer) also renders

RUN=GuestSessionService + DisplayActivity (T394 pattern), then `nautilus --new-window /home/lodos` by command with the live phosh environ plus the T339 Plan B client env (VK_ICD_FILENAMES=/opt/lodos-gpu/panvk, MESA_VK_WSI_DEBUG=sw, GALLIUM_DRIVER=zink, MESA_GLES_VERSION_OVERRIDE=3.0, GDK_GL=gles, LIBGL_KOPPER_DRI2=1, GSK_DEBUG=renderer, MESA_DEBUG=1).

EVIDENCE:
- nautilus stderr: `Environment variable GSK_RENDERER=ngl set, trying GskGLRenderer`, `Using renderer 'GskGLRenderer' for surface 'GdkWaylandToplevel'`; cairo run: `GskCairoRenderer`. No crash, SIGSEGV, ANR or PanVK CSF error in either log.
- keeper.log: `13:11:50 dim` happened during the ngl run; the app stayed visible because the live keeper now skips BlackActivity while DisplayActivity is top. topResumedActivity stayed `org.lodos.app/.DisplayActivity` before and after both client launches.
- phoc, phosh and nautilus processes all alive after launch; lodos-wl `LODOS_WL_STATS dmabuf=0 shm=54` (SHM copy path only) and `present_total` advanced.
- Screenshot (ngl): docs/screens/T395-nautilus.png (1220x2712, mean 48.9, stddev 55.9), Nautilus home grid visible with the session wallpaper/header.
- Remaining non-fatal nautilus stderr: Mutter ServiceChannel unavailable, Tracker3/gvfs UDisks2 monitors absent, `network:///` mount warning; none affect rendering.

## Scroll profile T396

CLIENT_MS=41.2
PHOC_MS=41.1
LODOSWL_MS=11.4
SHM_FORMAT=Xrgb8888
TOP_THREAD=lodos-wl:53.0
A_FPS=24.0
B_FPS=23.5
C_FPS=NA
BOTTLENECK=pacing A/B stay near 24 FPS with ~41 ms client commits while lodos-wl convert+post is 11.4 ms; bypassing phoc does not change cadence.

A/B used `gtk4-demo --run=listview_colors`, Cairo rendering, the same ten swipes, and the SHM copy path. B connected directly to lodos-wl. The per-thread CPU sample's highest matching thread was lodos-wl at 53%; gtk4-demo peaked at 48% and phoc at 35%. C was not run because the installed APK does not contain `libtawcroot.so`, so GuestLaunch cannot select its tawcroot runner in this setup. Raw captures are under `build/t394/`.

## T401 async SHM copy
A single worker should own SHM conversion and presentation, with one replaceable pending job so newer commits supersede work that has not started.
The worker must access each mapped buffer only inside `with_buffer_contents`; its completion returns through an event-loop channel, where `wl_buffer.release` is sent.
Frame callbacks are committed to the pending callback queue and completed at the next Choreographer vsync without waiting for conversion.
The PC path remains synchronous, and FrameCache plus damage-row copying remain the conversion inputs.
EXPECTED_CLIENT_MS=30

## T401 async SHM copy
SHM conversion and presentation run on a dedicated worker with one latest-wins pending slot.
The event loop retains each wl_buffer until the worker completion message arrives, then releases it.
Frame callbacks are scheduled on the next Choreographer vsync without waiting for conversion.
Damage-row reuse and the per-layer frame cache remain in the copy path.
EXPECTED_CLIENT_MS=30

## T390 app glmark2 crash

ROOT_CAUSE=files/gpu/panvk/libvulkan_panfrost.so was an older user-owned/unmarked R80 PanVK binary (SHA prefix `385042d8ece1`), so the app loaded it instead of the APK's manifest-pinned PanVK build; that stale driver SIGSEGVed glmark2 before FPS output. The graphics environment was not the cause: the app runner and passing `phone-gpu-client.sh` both use zink, `VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json`, `EGL_PLATFORM=wayland`, `LIBGL_KOPPER_DRI2=1`, the same Mesa library path, and unset `MESA_VK_WSI_DEBUG`. Their Wayland socket/runtime paths differ to match their respective compositor sockets.
FIX=GuestSessionService invokes BundledDriverInstaller before building/starting the guest plan; with the APK manifest, it replaces legacy, unmarked, or SHA-mismatched files only in files/gpu/panvk. phone-app-zc.sh reports the installed library SHA-256. With the bundled library installed, all three glmark2 build scenes completed without a crash.
FPS_APP=276 (median; acceptance rerun, 3 x 10 s)
DRIVER_SHA ok: `0893a28f3b3f3b7f0b54146a2647e3ce4bc6702771cabde0bb9d737190c64af0` matched the host `build/panvk-kbase-glibc/libvulkan_panfrost.so`. `APP_ZC_DMABUF=0`, `APP_SHM_COPY=37`; zero-copy remains out of scope. No backtrace was available from the earlier T389 crash capture; the crash did not reproduce after installing the correct bundled driver.

T391 attempt 4 acceptance rerun (2026-12-03): `bash orch/accept/T391.sh` rebuilt/staged the patched wlroots, installed the APK, and completed all three glmark2 runs (`FPS=260,258,279`, `CRASH=0`). Final counters were `APP_ZC_DMABUF=22 APP_SHM_COPY=0`. The log timeline shows dmabuf reached 21 by 18:00:32.132, while glmark2's client did not connect until 18:00:32.547; it then stayed at 22 through the end of the three benchmarks. This confirms AHB-only app presentation and a gap in phoc output commits during the active client workload; the counter is not merely blocked by the benchmark failing or SHM fallback. Acceptance still fails the >=100 dmabuf threshold. `FALLBACK=SHM only on AHB allocation/presentation setup failure; none observed`.

T391 attempt 3 rerun (2026-12-03): latest unmodified acceptance output reports `APP_ZC_DMABUF=35 APP_SHM_COPY=0 FPS_APP=272 CRASH=0`. The AHB path remains selected with no fallback, but still falls below the required 100 commits. The benchmark's FPS does not prove Wayland commits are reaching phoc; the prior trace recorded `zink: could not create swapchain`. `GAP=acceptance's glmark2 client reports FPS while failing to establish a functioning Wayland swapchain, so phoc receives too few redraw commits to reach 100 AHB presents`. `FALLBACK=SHM only after AHB allocation or present setup failure; none observed`.

## T419 app glmark2 swapchain

ROOT_CAUSE=patches/tawc/0005-tawcroot-swallow-fchmod-eacces-on-memfd.patch (`third_party/src/tawc/tawcroot/src/syscalls_fs.c:handle_fchmod`): the APK desktop session runs `phoc` under `tawcroot -i 1000:1000`, where `tawcroot` emulates `/dev/shm` via `memfd_create`. Android SELinux denies `fchmod` on memfds with `EACCES`, and `handle_fchmod` only swallowed `EPERM`/`EACCES` when `tawcroot_identity_euid() == 0`. That caused `wlroots` `allocate_shm_file_pair()` (`fchmod(rw_fd, 0)`) to fail in `wlr_linux_dmabuf_v1_create()` (`Failed to allocate shm file for format table`) and `wlr_keyboard_set_keymap()`. With no `zwp_linux_dmabuf_v1` global advertised by `phoc`, `glmark2-es2-wayland` (zink/PanVK) could not create a Wayland Vulkan swapchain (`zink: could not create swapchain`) and rendered offscreen.
APP_ZC_DMABUF=1406
FPS_APP=50
APP_SHM_COPY=0 CRASH=0 (`bash orch/accept/T419.sh`, `PASS`). `phoc` now logs `LODOS_NODRM linux-dmabuf v3 global (67 formats)`, `glmark2-es2-wayland` allocates dmabuf swapchain BOs (`1218x2712 fullscreen`, `zink Vulkan 1.4(Mali-G720 MC7 (MESA_PANVK))`), and `docs/screens/T389-app-zc.png` captures the live glmark2 horse frame.

## T389 app zero-copy

- `COPIES_REMOVED=wl_shm swapchain upload, phoc GLES2 wl_shm readback, lodos-wl ANativeWindow_lock CPU swizzle/blit (replaced by client linux-dmabuf -> phoc gles2/zink -> AHB-WSI AHardwareBuffer + KCPU sync_file acquire fence -> ASurfaceTransaction_setBuffer), plus blocking CPU wait in vkGetSemaphoreFdKHR (0008), synchronous same-queue semaphore CPU waits (0009), and synchronous tiler-heap drain/create on submit (0011-0013)`
- `FALLBACK=automatic SHM copy only when AHB-WSI allocation/import/ASurfaceControl present fails (logs LODOS_ZC fallback: <reason> once and keeps wl_shm copy path alive)`
- Zero-copy app default (`LodosSettings.kt` `KEY_ZERO_COPY=true` / `zeroCopy: Boolean = true`, `GuestSessionService.kt` unsets `MESA_VK_WSI_DEBUG=sw` and sets `PANVK_KBASE_DMA_HEAP=/dev/dma_heap/mtk_mm`):
  - `APP_ZC_DMABUF=1885`
  - `APP_SHM_COPY=0`
  - `FPS_APP=145`
  - `CRASH=0`
  - `DRIVER_SHA=6e8169c8f5505bd33876f8ab442d1c8106379688c5b4eae6fa981c0619d58751` (matches host `build/panvk-kbase-glibc/libvulkan_panfrost.so`)
  - Screenshot: `docs/screens/T389-app-zc.png`
- Same-scene copy-path comparison (`zeroCopy=false`, `WLR_RENDERER=pixman`, `MESA_VK_WSI_DEBUG=sw`, 3x `glmark2-es2-wayland --fullscreen -b build:duration=10.0`):
  - `FPS_APP=54` (`54, 54, 55` FPS across the 3 runs; `lodos-wl` `present_rate=31.4-38.1fps`; `APP_ZC_DMABUF=0 APP_SHM_COPY=1106`)
  - Zero-copy speedup on the same scene: `145` vs `54` FPS (`2.69x`), with `0` SHM copies vs `1106`.
- Cold-start verification (`am force-stop org.lodos.app` then `am start -W -n org.lodos.app/.MainActivity`): `COLD_START_DESKTOP_S=2` (`DisplayActivity` shown and `phosh` running within 2 s; no shell-started service).

## App zero-copy scroll T389

`T394_GSK_RENDERER=ngl T396_DEMO=listview_colors bash scripts/phone-app-scroll.sh` (PanVK `0008`–`0013`, `T394_SW_WSI=0`, `PANVK_KBASE_DMA_HEAP=/dev/dma_heap/mtk_mm`, zero-copy AHB+fence path, `lodos-wl` pre-armed grace vsync):

- `APP_SCROLL_FPS=52`
- `RENDERER=GskGLRenderer`
- `PHOC_RENDERER=gles2`
- `REFRESH_HZ=60`
- `CLIENT=gtk4-demo --run=listview_colors`
- `SCROLL_DIFF=2491230`
- Per-second `lodos-wl` `present_rate=` samples across the run: `53.7, 54.7, 51.0, 54.6, 51.9, 51.2, 56.9` fps during swiping, plus `42.8` fps in the post-swipe deceleration tail (`c2d_avg_us=9221`, `c2d_max_us=17772` vs `19177` before grace-vsync pre-arm, `LODOS_WL_STATS dmabuf=607 shm=0`). Post-change `scripts/phone-app-zc.sh`: `APP_ZC_DMABUF=1858 APP_SHM_COPY=0 FPS_APP=131 CRASH=0`.
- **Stage profile (`PROFILE=1`, `WAYLAND_DEBUG=1`, `APP_SCROLL_FPS=53`, `A_FPS=55.5`)**: `CLIENT_MS=17.3`, `PHOC_MS=17.0`, `TOP_THREAD=gtk4-demo:42.0`. Across 419 active frames in `phoc-trace.log`, `gtk4-demo` (`wl_callback.done -> commit`) took `9.26 ms` median (`p90=14.32 ms`, `32/419 > 16.67 ms`); `phoc` took `2.70 ms` median (`host_done -> phoc_commit`) when `gtk4-demo` committed before `host_done` (406 frames) and `7.62 ms` median (`gtk_commit -> phoc_commit`, `p90=11.42 ms`) when `gtk4-demo` committed after `host_done` (206 frames), with `lodos_ahb_buffer_present` (`T387TS`) `wait_ms=0.01-0.03` and `present_ms=0.03-0.44` (`AHB_FENCE_PRESENTS=1`). Of 45 active vsync misses (`gap > 22 ms`), 15 committed `12.62-15.89 ms` after `prev_hd` (prior to the `16.67 ms` vsync); the rest coincided with `input swipe` `touch down` drag-slop pauses (`~51-71 ms` after `touch down`) or `gtk4-demo + phoc` exceeding `16.67 ms`. Pre-arming one grace vsync in `native/lodos-wl/src/lib.rs` reduced `c2d_max_us` (`19177 -> 17772`) and `c2d_avg_us` (`10135 -> 9221`).
- **Observed gap vs `>= 60` scroll gate**: Active panel mode on this phone (`dumpsys SurfaceFlinger` / `dumpsys display`) is locked to `60.00 Hz` (`REFRESH_HZ=60`) because HyperOS (`POWER_SAVE_MODE_OPEN=1`, `mIsPowerSaveModeEnabled=true`, `user_refresh_rate=60`, `peak_refresh_rate=60`, `mIgnorePreferredRefreshRate=true`) votes `PRIORITY_MIUI_REFRESH_RATE -> mMaxRefreshRate=60.0` and clamps `mDisplayModeSpecs` to `(0.0 60.0)` regardless of `DisplayActivity`'s `120.00001 Hz` mode request (and `settings put` is forbidden by `GEMINI.md`). Because `lodos-wl` paces `phoc` `wl_surface.frame` to `AChoreographer` (`60.00 Hz` ceiling) and `phone-app-scroll.sh` averages `present_rate=` across active + post-swipe deceleration buckets (`42.8` fps tail) and truncates (`printf "%d"`), `APP_SCROLL_FPS` cannot reach `>= 60` while `REFRESH_HZ=60` (vs the `Phone REFRESH_HZ 120` assumption in `orch/tasks/T389.md`). Note `FPS_APP=131-153` already proves the compositor + PanVK pipeline exceeds 120 FPS when unthrottled by `60 Hz` `wl_surface.frame`.
- T389 a6 re-measure at 120 Hz (`REFRESH_HZ=120`, battery saver off, `T394_GSK_RENDERER=ngl T396_DEMO=listview_colors bash scripts/phone-app-scroll.sh`): `APP_SCROLL_FPS=47`; `lodos-wl` `present_rate=` 49.7/49.5/48.1/47.4/45.8/48.9/49.7/39.6; `LODOS_WL_STATS dmabuf=732 shm=0`. Tried: frame callbacks sent immediately on commit (no vsync gate) gave `APP_SCROLL_FPS=47` again, so the vsync gate is not the limiter; reverted. Still open: ~50 FPS ceiling is steady across 60 Hz and 120 Hz runs (suspect client/phoc per-frame cost + GTK frame clock pacing, or the 20 ms kbase CSF wait cap in `panvk_vX_gpu_queue.c`). Gate `>= 60` not met.

