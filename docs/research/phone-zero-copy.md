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

Attempt 4 acceptance was rerun after T343. `CRASH=0`, screenshot captured, and `PANVK_DEBUG=no_crc` avoided the previously observed kbase CRC-init fault. Clearing inherited `MESA_VK_WSI_DEBUG` did not change presentation: the Vulkan Wayland queue still bound `wl_shm`, observed `zwp_linux_dmabuf_v1` v3, but sent no dmabuf bind/create-params requests. So this run confirms GPU rendering and clean WSI startup, but does not prove dma-buf presentation; `orch/accept/T316.sh` still fails its `DMABUF=1` check. Next diagnose why Mesa's runtime WSI selects its SHM device path despite the PanVK ICD and advertised v3 formats before another benchmark.

T316 follow-up: `scripts/phone-gpu-client.sh` now explicitly installs `build/panvk-kbase-glibc` and sets `PANVK_KBASE_DMA_HEAP` to the same heap used by the host AHB path. The prior default selected the `panvk-jim` binary, whose export callback is unimplemented. With kbase selected, phoc logs `kbase_kmod_bo_alloc_dmabuf: succeeded` for its output buffer and no longer reports `bo_export is not implemented`; the Mesa 26.2.5 glmark2 client still segfaults during EGL surface startup, before `GL_RENDERER`, frame output, or dmabuf requests. Latest acceptance metrics remain `CLIENT_RENDERER=unknown`, `DMABUF=0`, `FPS_GPU=0`, `FPS_SW=14`, `CRASH=1`. Thus the exporter selection issue is fixed, but this run still does not prove GPU client presentation.

T358 follow-up (attempt 5): patched kbase PanVK WSI now enables the dma-buf WSI capability based on `kbase_kmod_supports_dmabuf()` alone; the DRI3 environment switch only selects its raw-FD transport. The phone guest update reported the kbase PanVK GPU, and zink probes reported `zink Vulkan 1.4(Mali-G720 MC7 (MESA_PANVK))`. The glmark2 run did not complete: after phoc/client startup and a frame dump, adb lost the phone. No valid `DMABUF`, `FPS_GPU`, `FPS_SW`, or `CRASH` acceptance metrics were collected; acceptance remains unverified. The fresh screenshot is a captured run frame, not proof of linux-dmabuf use.

Attempt 6 reached the GPU dmabuf WSI path: Wayland debug counted 16 `zwp_linux_buffer_params_v1` requests, and Mesa reported successful kbase dma-buf BO allocations. The renderer was zink/PanVK. Rendering then hit CSF fatal exception `0xC1`; queue wait/submit returned `VK_ERROR_DEVICE_LOST`, so glmark2 never produced GPU FPS and the captured framebuffer was black. The software run completed at 12 FPS. Acceptance fails because a positive GPU FPS is required; the DMABUF=1 result proves the WSI selection fix but not stable presentation. Several old phoc/glmark2 guest sessions were still running on the phone and share the same Mali device; their interference is possible but not established. The T316 runner now uses a dedicated abstract Wayland socket and per-run guest scratch directory to avoid colliding with those sessions. No driver patch was made in this attempt.

Attempt 8 added the upstream-reported 64-bit `fn_addr` fix for the provoking-vertex helper and rebuilt PanVK successfully. The client used the rebuilt library (phone and host SHA-256 matched), bound linux-dmabuf and submitted three zero-copy frames, but still hit CSF fatal exception `0xc1` (sideband `0x41000` in the client log), followed by `VK_ERROR_DEVICE_LOST`. Acceptance reported `DMABUF=0` because its filtered request counter did not flush before the timeout, `FPS_GPU=0`, `FPS_SW=0`, `ZC_COUNT=3`, and `CRASH=1`. The patch is applied, but this T316 run does not verify that it fixes the observed fault.

Attempt 9 reran with the same rebuilt library and refreshed the screenshot. Raw client trace confirms the GPU path: zink/PanVK created four linux-dmabuf buffers (`create_params`, `add`, `create_immed`), then hit CSF fatal `0xc1` (sideband `0x6e000`) and `VK_ERROR_DEVICE_LOST`. Phoc independently reported `0xc1` (sideband `0x6e100`); it presented three zero-copy frames. The benchmark stalled before FPS output and the software comparison, so acceptance reported `DMABUF=0`, `FPS_GPU=0`, `FPS_SW=0`, `CRASH=1`; the zero count is a log-flush artifact, not absence of dmabuf requests. The current run does not establish whether the fault is a PanVK command address or an imported-buffer mapping: sideband values alone do not identify the fault VA/access, and the 64-bit helper fix did not prevent it. Keep that patch's effect unverified and capture the kbase page-fault VA/access/source before another driver change.

Finding: the compositor side is not the only blocker. Debian's Mesa 25.0.7 `libEGL` Wayland platform needs a DRM render node for its DRM/dmabuf path; the guest has none (`/dev/dri/card0` is system-owned and unreadable by the shell uid), so it silently falls back to swrast (`mesa egl swrast display queue`, `wl_shm` buffers) even with zink on PanVK. The patched Mesa 26.2.5 EGL build completed, but the first Wayland GPU client segfaulted before reporting `GL_RENDERER` or sending linux-dmabuf requests. Logs also show PanVK `kbase: bo_export is not implemented` / `Unable to get a valid memory fd` during dma-buf attempts. This run does not verify a presentable GPU client; the Wayland v3 global itself remains visible to clients.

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
- `dumpsys display` confirms `PRIORITY_APP_REQUEST_BASE_MODE_REFRESH_RATE -> 120.00001`, and `dumpsys SurfaceFlinger` confirms `SurfaceView[...DisplayActivity](BLAST) requestedFrameRate: {120.00 Hz FrameRateCompatibility::Default}`.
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
