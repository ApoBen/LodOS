# Guest dma-buf Import Feasibility: Turnip (KGSL) and PanVK (kbase)

## Summary

The T220 zero-copy WSI architecture allocates an `AHardwareBuffer` (AHB) on the
Android host, sends its underlying `dma-buf` file descriptor over `AF_UNIX`
`SOCK_SEQPACKET` (`SCM_RIGHTS`) to the Linux glibc proot guest, and asks the
guest Vulkan driver to import that `dma-buf` via `VK_EXT_external_memory_dma_buf`
and `VK_EXT_image_drm_format_modifier`.

Source-level inspection across upstream Mesa `mesa-26.2.5`, JimVulkan/mali-panvk,
zenithblue-oss/panvk-kbase-android, and on-device LodOS probes yields a split
verdict:

- **Adreno tablet (Galaxy Tab S9 Ultra, Turnip over KGSL):** **Works in upstream
  Mesa (`mesa-26.2.5`) without driver patches**, using `IOCTL_KGSL_GPUOBJ_IMPORT`
  with `KGSL_USER_MEM_TYPE_DMABUF`. Because our guest build
  (`scripts/build-turnip-glibc.sh`) disables WSI platforms (`-Dplatforms=`),
  import succeeds regardless of `/dev/dma_heap` availability as long as `/dev/kgsl-3d0`
  and `VK_EXT_image_drm_format_modifier` (`DRM_FORMAT_MOD_LINEAR` or matching UBWC)
  are used cleanly.
- **Mali phone (POCO X7 Pro, Dimensity 8400 / Mali-G720, PanVK over kbase):**
  **Extension and ioctl path exist, but conditional on DDK import contract.**
  PanVK advertises `VK_EXT_external_memory_dma_buf` and `VK_EXT_image_drm_format_modifier`,
  and `kbase_kmod` implements `KBASE_IOCTL_MEM_IMPORT` (`BASE_MEM_IMPORT_TYPE_UMM = 2`).
  However, MediaTek CSF DDKs return `BASE_MEM_NEED_MMAP` rather than `BASE_MEM_SAME_VA`,
  which can trip JimVulkan/mali-panvk (`kbase_kmod.c`), whereas the MediaTek
  gralloc `native_handle_t` puts the `dma-buf` at `fds[1]` (not `fds[0]`). Both
  devices share the host app UID inside proot, avoiding cross-UID SELinux denials
  for `SCM_RIGHTS`-passed descriptors, but an on-device probe is mandatory for T220-2.

## Turnip KGSL

LodOS compiles the guest Turnip driver from pinned upstream Mesa tag `mesa-26.2.5`
(`ddaf85e353442d9d7f192fdcf1823e652e3f2ee3`) via `scripts/build-turnip-glibc.sh`
with `-Dvulkan-drivers=freedreno -Dfreedreno-kmds=kgsl -Dplatforms=`. Detailed
flags and runtime validation are documented in `docs/research/turnip-tablet.md`
and `docs/research/turnip-android.md`.

### Upstream dma-buf Import Path

1. **Extension advertisement:** In Mesa [`tu_device.cc`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/mesa-26.2.5/src/freedreno/vulkan/tu_device.cc#L228),
   `tu_physical_device_get_extensions` unconditionally sets
   `.KHR_external_memory_fd = true`, `.EXT_external_memory_dma_buf = true`, and
   `.EXT_image_drm_format_modifier = true` for all Freedreno/Turnip builds,
   regardless of whether the active kernel backend is MSM DRM or KGSL.
2. **Memory allocation & import dispatch:** Inside `tu_AllocateMemory`
   ([`tu_device.cc#L3706-L3717`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/mesa-26.2.5/src/freedreno/vulkan/tu_device.cc#L3706-L3717)),
   when `VkImportMemoryFdInfoKHR` supplies `VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT`
   (or `OPAQUE_FD_BIT`), Turnip calls `tu_bo_init_dmabuf(device, &mem->bo, allocationSize, alloc_flags, fd_info->fd)`
   and closes `fd_info->fd` on `VK_SUCCESS`. (By contrast, direct `AHardwareBuffer`
   import in the same function is guarded by `#if DETECT_OS_ANDROID`, which is
   why the glibc guest must receive a raw `dma-buf` fd instead.)
3. **KGSL ioctl sequence:** In [`tu_knl_kgsl.cc#L345-L403`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/mesa-26.2.5/src/freedreno/vulkan/tu_knl_kgsl.cc#L345-L403),
   `kgsl_bo_init_dmabuf` builds `struct kgsl_gpuobj_import_dma_buf { .fd = fd }`
   and submits `IOCTL_KGSL_GPUOBJ_IMPORT` with `.type = KGSL_USER_MEM_TYPE_DMABUF`.
   It then queries `IOCTL_KGSL_GPUOBJ_INFO` to retrieve the mapped GPU IOVA (`gpuaddr`)
   and kernel-aligned size, and stores `os_dupfd_cloexec(fd)` in `bo->shared_fd`.
   Both `dma_buf` mmap (`kgsl_bo_map`) and `kgsl_bo_export_dmabuf` work on the
   imported BO.
4. **Why `/dev/dma_heap` failures do not block guest import:** During init in
   [`tu_knl_kgsl.cc#L1800-L1826`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/mesa-26.2.5/src/freedreno/vulkan/tu_knl_kgsl.cc#L1800-L1826),
   Turnip attempts to open `/dev/dma_heap/system` or `/dev/ion` only to back
   *newly exported* shareable allocations (`TU_BO_ALLOC_SHAREABLE`). Even if an
   Android app SELinux domain denies `/dev/dma_heap` access (a risk only when the
   guest allocates and exports), **importing** a host-allocated AHB `dma-buf`
   requires only `IOCTL_KGSL_GPUOBJ_IMPORT` on the already-verified KGSL device
   node (confirmed openable by the guest in `docs/research/turnip-tablet.md`).
5. **UBWC & DRM format modifiers:** Turnip queries `KGSL_PROP_UBWC_MODE`
   ([`tu_knl_kgsl.cc#L1844-L1936`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/mesa-26.2.5/src/freedreno/vulkan/tu_knl_kgsl.cc#L1844-L1936))
   and exports/imports `DRM_FORMAT_MOD_QCOM_COMPRESSED` (UBWC), `DRM_FORMAT_MOD_QCOM_TILED2`,
   `DRM_FORMAT_MOD_QCOM_TILED3`, and `DRM_FORMAT_MOD_LINEAR`
   ([`tu_device.cc#L4413-L4425`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/mesa-26.2.5/src/freedreno/vulkan/tu_device.cc#L4413-L4425)).
   To avoid UBWC metadata layout mismatches between Android gralloc and Turnip,
   T220 should initially request linear host AHBs (`AHARDWAREBUFFER_USAGE_CPU_READ_OFTEN`
   or explicit `DRM_FORMAT_MOD_LINEAR` via `VkImageDrmFormatModifierExplicitCreateInfoEXT`)
   before testing `DRM_FORMAT_MOD_QCOM_COMPRESSED`.

## PanVK kbase

Upstream Mesa lacks a `mali_kbase` kernel backend (`patches/panvk-kbase/README.md`).
LodOS targets two kbase-enabled PanVK builds (`docs/research/mali-ahb-import.md`
and `docs/research/panvk-kbase.md`):

- `scripts/build-panvk-jim-glibc.sh` (active MIT build from JimVulkan/mali-panvk,
  tested working on POCO X7 Pro with PanVK + Zink).
- `scripts/build-panvk-kbase-glibc.sh` (local-only research build applying the
  zenithblue-oss patch series onto Mesa `5a07217f034b`).
- theonuverse/panvk-kbase-termux remains README-only with no driver code or
  build scripts (`29b0122a896d`).

### Extension Support and kbase Import Mechanics

1. **Vulkan extensions:** In [`panvk_vX_physical_device.c`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c)
   (and JimVulkan's [`panvk_vX_physical_device.c#L71-L188`](https://github.com/JimVulkan/mali-panvk/blob/58f2c55854bd48b18df756edb11f187af9cd2fde/src/panfrost/vulkan/panvk_vX_physical_device.c#L71-L188)),
   PanVK unconditionally advertises `VK_KHR_external_memory_fd`,
   `VK_EXT_external_memory_dma_buf`, `VK_EXT_external_memory_acquire_unmodified`,
   and `VK_EXT_image_drm_format_modifier`. Inside [`panvk_device_memory.c#L92-L103`](https://github.com/JimVulkan/mali-panvk/blob/58f2c55854bd48b18df756edb11f187af9cd2fde/src/panfrost/vulkan/panvk_device_memory.c#L92-L103),
   `VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT` delegates to `pan_kmod_bo_import`.
2. **kbase ioctl (`KBASE_IOCTL_MEM_IMPORT` / `BASE_MEM_IMPORT_TYPE_UMM`):** Both
   JimVulkan/mali-panvk ([`kbase_kmod.c#L770-L837`](https://github.com/JimVulkan/mali-panvk/blob/58f2c55854bd48b18df756edb11f187af9cd2fde/src/panfrost/lib/kmod/kbase_kmod.c#L770-L837))
   and zenithblue-oss/panvk-kbase-android ([`kbase_kmod.c#L1465-L1520`](https://github.com/zenithblue-oss/panvk-kbase-android/blob/cf70e02b918e1864cbcd746a7fefa57b96c673ce/patches/kbase-common/files/src/panfrost/lib/kmod/kbase_kmod.c#L1465-L1520))
   import an external `dma-buf` fd via `KBASE_IOCTL_MEM_IMPORT` (with fallback to
   40-byte `KBASE_IOCTL_MEM_IMPORT_40` in JimVulkan) passing `.type = BASE_MEM_IMPORT_TYPE_UMM`
   (`2`) and a pointer to the `int dmabuf_fd` in `phandle`. Note also `kbase_kmod_bo_export`
   returns `-1` in JimVulkan: the guest **cannot export** a kbase BO as a `dma-buf`
   (matching our vendor Vulkan probe in `docs/research/ahb-dmabuf.md`).
3. **MediaTek `NEED_MMAP` vs `SAME_VA` nuance:** Look closely at
   `zenithblue-oss` [`kbase_kmod.c#L1493-L1519`](https://github.com/zenithblue-oss/panvk-kbase-android/blob/cf70e02b918e1864cbcd746a7fefa57b96c673ce/patches/kbase-common/files/src/panfrost/lib/kmod/kbase_kmod.c#L1493-L1519)
   versus JimVulkan [`kbase_kmod.c#L789-L826`](https://github.com/JimVulkan/mali-panvk/blob/58f2c55854bd48b18df756edb11f187af9cd2fde/src/panfrost/lib/kmod/kbase_kmod.c#L789-L826).
   Zenithblue explicitly documents that MediaTek CSF uAPI 1.21 returns `BASE_MEM_NEED_MMAP`
   (where `req.out.gpu_va` is a real GPU VA or kernel mmap cookie paired with
   mapping `dmabuf_fd` for CPU pointers), whereas JimVulkan passes `BASE_MEM_SAME_VA`,
   forces `mmap(..., dev->fd, req.out.gpu_va)`, and overwrites `bo->gpu_va` with
   the CPU `mmap` address. If MT6899 CSF DDK rejects `BASE_MEM_SAME_VA` or sets
   `BASE_MEM_NEED_MMAP` on `BASE_MEM_IMPORT_TYPE_UMM`, JimVulkan may require a
   targeted MIT-compatible patch separating `NEED_MMAP` handling.
4. **AFBC and cache coherency:** PanVK disables `is_io_coherent` in `kbase_kmod`
   ([`zenithblue kbase_kmod.c#L352-L362`](https://github.com/zenithblue-oss/panvk-kbase-android/blob/cf70e02b918e1864cbcd746a7fefa57b96c673ce/patches/kbase-common/files/src/panfrost/lib/kmod/kbase_kmod.c#L352-L362);
   [`JimVulkan kbase_kmod.c#L428`](https://github.com/JimVulkan/mali-panvk/blob/58f2c55854bd48b18df756edb11f187af9cd2fde/src/panfrost/lib/kmod/kbase_kmod.c#L428)),
   keeping GPU-visible linear swapchain images explicit-sync via `SYNC_FD` semaphores
   (`vkQueueSubmit` wait/signal fds) and avoiding CPU cached aliasing. For AFBC,
   `PANVK_DEBUG=wsinoafbc` / `PANVK_DEBUG=noafbc` or explicit `DRM_FORMAT_MOD_LINEAR`
   on swapchain `VkImage` creation avoids vendor gralloc AFBC header mismatches
   (`YTR`/superblock layout) on initial bring-up.

## Android AHB fd

### Cross-Process `SCM_RIGHTS` Passing Under `untrusted_app`

1. Under LodOS, `lodos-wl` runs inside the Android app process (`u:r:untrusted_app:s0`)
   and spawns the proot Linux guest under the **same Android UID** (`app_uXaY`).
2. When `lodos-wl` allocates an `AHardwareBuffer` with `AHARDWAREBUFFER_USAGE_GPU_SAMPLED_IMAGE`
   and `AHARDWAREBUFFER_USAGE_GPU_FRAMEBUFFER` (plus `COMPOSER_OVERLAY` for scanout)
   and sends the extracted `dma-buf` fd over a private `AF_UNIX` `SOCK_SEQPACKET`
   socket via `SCM_RIGHTS` (`native/lodos-wl/src/ahb_server.rs` and
   `native/vk-bridge/icd/ahb_wsi_client.c`), the guest receives a duplicated kernel
   `struct file *` pointing to the same `dma_buf`.
3. Same-UID `SCM_RIGHTS` over app-created Unix sockets is standard Android binder/pipe
   behavior and is **not blocked by `untrusted_app` SELinux**, unlike opening
   `/dev/dma_heap` directly (whose `mtk_mm` / vendor heap nodes are gated in some
   OEM sepolicies, noted as open-to-verify in `docs/research/ahb-dmabuf.md`).

### Vendor `native_handle_t` Layout Pitfalls (Qualcomm vs MediaTek)

Never hardcode `handle->data[0]` as the `dma-buf` fd:

- **Qualcomm gralloc (`gralloc.qcom` / `qti` mapper):** Typically places the
  primary pixel buffer `dma-buf` at `data[0]`, with optional metadata/secondary
  fds afterwards (note Mesa Android WSI at `tu_device.cc#L3721` assumes `data[0]`).
- **MediaTek gralloc (verified on POCO X7 Pro in `docs/research/ahb-dmabuf.md`):**
  Returns `numFds = 3, numInts = 62`:
  - `data[0]` = `anon_inode:gralloc_extra` (NOT a dma-buf; `KBASE_IOCTL_MEM_IMPORT` fails with `ENOMEM`).
  - `data[1]` = `dmabuf` (`exp_name = mtk_mm-uncached`, size `3747840` bytes for 1280x720 RGBA8).
  - `data[2]` = `memfd` (`gralloc_shared_memory` metadata).

Therefore, host-side extraction (`lodos-wl`) must inspect every fd in `0..numFds`
(checking `/proc/self/fd/<fd>` readlink for `dmabuf` / `/dmabuf:` or probing
`lseek(fd, 0, SEEK_END)` + `DMA_BUF_IOCTL_*`, matching [`zenithblue 008-ahb-dma-buf-finder.patch`](https://github.com/zenithblue-oss/panvk-kbase-android/blob/cf70e02b918e1864cbcd746a7fefa57b96c673ce/patches/android/008-ahb-dma-buf-finder.patch)
and [`0133-pan-kmod-kbase-dma-buf-BOs-from-gralloc-without-a-dm.patch`](https://github.com/zenithblue-oss/panvk-kbase-android/blob/cf70e02b918e1864cbcd746a7fefa57b96c673ce/patches/jm-v7-wip/0133-pan-kmod-kbase-dma-buf-BOs-from-gralloc-without-a-dm.patch))
so it selects `data[0]` on Adreno and `data[1]` on MediaTek automatically.

## Verdicts

| Target Device | GPU & KMD | Guest Driver | Status | Blocking / Patch Notes |
|---|---|---|---|---|
| **Samsung Galaxy Tab S9 Ultra** | Adreno 740 (`/dev/kgsl-3d0`) | Mesa `mesa-26.2.5` Turnip (`scripts/build-turnip-glibc.sh`) | **Works (no Mesa patch needed)** | Use `VK_IMAGE_TILING_DRM_FORMAT_MODIFIER_EXT` with `DRM_FORMAT_MOD_LINEAR` initially; host scans `native_handle_t` fds for the `dma-buf`. Needs T220-2 app-UID probe for stride/UBWC. |
| **POCO X7 Pro** | Mali-G720 MC7 (`/dev/mali0`) | JimVulkan/mali-panvk (`scripts/build-panvk-jim-glibc.sh`) | **Needs verification / possible small MIT patch** | `VK_EXT_external_memory_dma_buf` + `KBASE_IOCTL_MEM_IMPORT` (`BASE_MEM_IMPORT_TYPE_UMM`) are wired, but MTK CSF `BASE_MEM_NEED_MMAP` contract vs JimVulkan `SAME_VA` `mmap` and `mtk_mm-uncached` size alignment must be verified in T220-2. Host MUST select `fds[1]`, not `fds[0]`. |

## Probe plan

Minimal on-device **T220-2** verification before wiring `wsi_wayland.c`:

1. **Host side (`untrusted_app` JNI / `ahb-selftest`):** Allocate one
   `1280x720` `R8G8B8A8_UNORM` `AHardwareBuffer` with `AHARDWAREBUFFER_USAGE_GPU_SAMPLED_IMAGE | AHARDWAREBUFFER_USAGE_GPU_FRAMEBUFFER | AHARDWAREBUFFER_USAGE_COMPOSER_OVERLAY`.
   Log `AHardwareBuffer_describe` (`stride`), iterate `0..handle->numFds` reading
   fd targets and `lseek(..., SEEK_END)`, and pick the `dmabuf` fd (`data[0]` on
   Adreno, `data[1]` on MTK). Send it over `SOCK_SEQPACKET` `SCM_RIGHTS`.
2. **Guest side (`proot` glibc tiny Vulkan probe using `native/vk-bridge/icd/ahb_wsi_client.c`):**
   - Check device extensions include `VK_KHR_external_memory_fd`,
     `VK_EXT_external_memory_dma_buf`, `VK_EXT_image_drm_format_modifier`.
   - Call `vkGetMemoryFdPropertiesKHR(dev, VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT, fd, &props)`
     and confirm `memoryTypeBits != 0`.
   - Create a `1280x720` `VK_FORMAT_R8G8B8A8_UNORM` image with
     `VK_IMAGE_TILING_DRM_FORMAT_MODIFIER_EXT`, explicit `DRM_FORMAT_MOD_LINEAR`
     (`rowPitch = stride * 4`), bind imported `VkDeviceMemory`, clear to solid
     magenta `0xFFFF00FF` with an exported `SYNC_FD` fence, and wait on host.
3. **Host verification:** Wait acquire fence, `AHardwareBuffer_lock`, assert center
   pixel equals `0xFFFF00FF`. Expected pass line: `T220_PROBE_OK driver=<turnip|panvk> px=0xffff00ff`.
4. **Failure branch on Mali:** If `kbase_kmod_bo_import` logs `MEM_IMPORT of dma-buf fd ... failed`
   or `only a SAME_VA import is handled`, patch `kbase_kmod.c` in `patches/panvk-kbase/`
   to honor `BASE_MEM_NEED_MMAP` using `dmabuf_fd` for `bo_mmap` instead of `dev->fd`.

## References

1. [Mesa `mesa-26.2.5` `tu_knl_kgsl.cc`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/mesa-26.2.5/src/freedreno/vulkan/tu_knl_kgsl.cc)
2. [Mesa `mesa-26.2.5` `tu_device.cc`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/mesa-26.2.5/src/freedreno/vulkan/tu_device.cc)
3. [Mesa `main` `panvk_physical_device.c`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_physical_device.c)
4. [Mesa `main` `panvk_vX_physical_device.c`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c)
5. [JimVulkan/mali-panvk `kbase_kmod.c`](https://github.com/JimVulkan/mali-panvk/blob/58f2c55854bd48b18df756edb11f187af9cd2fde/src/panfrost/lib/kmod/kbase_kmod.c)
6. [JimVulkan/mali-panvk `panvk_device_memory.c`](https://github.com/JimVulkan/mali-panvk/blob/58f2c55854bd48b18df756edb11f187af9cd2fde/src/panfrost/vulkan/panvk_device_memory.c)
7. [JimVulkan/mali-panvk `panvk_vX_physical_device.c`](https://github.com/JimVulkan/mali-panvk/blob/58f2c55854bd48b18df756edb11f187af9cd2fde/src/panfrost/vulkan/panvk_vX_physical_device.c)
8. [zenithblue-oss/panvk-kbase-android `kbase_kmod.c`](https://github.com/zenithblue-oss/panvk-kbase-android/blob/cf70e02b918e1864cbcd746a7fefa57b96c673ce/patches/kbase-common/files/src/panfrost/lib/kmod/kbase_kmod.c)
9. [zenithblue-oss `003-pan-kmod-backend-hooks.patch`](https://github.com/zenithblue-oss/panvk-kbase-android/blob/cf70e02b918e1864cbcd746a7fefa57b96c673ce/patches/kbase-common/003-pan-kmod-backend-hooks.patch)
10. [zenithblue-oss `0133-pan-kmod-kbase-dma-buf-BOs-from-gralloc-without-a-dm.patch`](https://github.com/zenithblue-oss/panvk-kbase-android/blob/cf70e02b918e1864cbcd746a7fefa57b96c673ce/patches/jm-v7-wip/0133-pan-kmod-kbase-dma-buf-BOs-from-gralloc-without-a-dm.patch)
11. [zenithblue-oss `008-ahb-dma-buf-finder.patch`](https://github.com/zenithblue-oss/panvk-kbase-android/blob/cf70e02b918e1864cbcd746a7fefa57b96c673ce/patches/android/008-ahb-dma-buf-finder.patch)
12. [theonuverse/panvk-kbase-termux](https://github.com/theonuverse/panvk-kbase-termux)
13. [Android NDK `AHardwareBuffer` API Reference](https://developer.android.com/ndk/reference/group/a-hardware-buffer)
14. Local evidence: `docs/research/ahb-dmabuf.md`, `docs/research/mali-ahb-import.md`, `docs/research/panvk-kbase.md`, `docs/research/turnip-tablet.md`, `scripts/build-turnip-glibc.sh`, `scripts/build-panvk-jim-glibc.sh`, `native/lodos-wl/src/ahb_server.rs`, `native/vk-bridge/icd/ahb_wsi_client.c`.
