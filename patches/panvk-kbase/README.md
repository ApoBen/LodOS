# patches/panvk-kbase — PanVK glibc aarch64 (kbase) build, T177/T181

Status: **glibc aarch64 PanVK with the kbase (/dev/mali0) backend builds — LOCAL-ONLY until license cleared.** `scripts/build-panvk-kbase-glibc.sh` (default `LODOS_KBASE_SRC=zenithblue`) produces `build/panvk-kbase-glibc/libvulkan_panfrost.so` (ARM aarch64 ELF, exports `vk_icdGetInstanceProcAddr`, kbase device path `/dev/mali%d` compiled in) and `panfrost_icd.aarch64.json`. Not run on a device yet (T171).

## LOCAL-ONLY until license cleared

The kbase backend source is **not LodOS code and has no LICENSE file upstream**. Per coordinator decision (review69, ai.md D31, OPEN review66):

- The kbase series is taken at build time from `zenithblue-oss/panvk-kbase-android` into `third_party/src/panvk-kbase-android/` (gitignored). It is applied onto a git worktree staged at `build/panvk-kbase-src/src/` from the pinned Mesa clone in `third_party/src/panvk-kbase/` (both gitignored).
- Nothing from that series is copied into `patches/`, `src/` or any tracked path. `orch/accept/T181.sh` checks that no `KBASE_IOCTL_` code is tracked.
- Built artifacts (`build/panvk-kbase-glibc/`) are for private device testing only. Do not put them in the APK or distribute them until the license question is answered.
- Upstream's own `LICENSES/README.md` says the tree is not uniformly MIT and that the kbase UAPI headers are GPL-2.0 WITH Linux-syscall-note.

## Upstream sources (pinned)

- Mesa: https://gitlab.freedesktop.org/mesa/mesa.git, commit `5a07217f034b3e50d8c7c7794f97a2df1742613b` (26.3.0-devel). License: Mesa upstream (MIT/X11 + Khronos).
- Kbase series: https://github.com/zenithblue-oss/panvk-kbase-android, commit `cf70e02b918e1864cbcd746a7fefa57b96c673ce`. Its `sources.lock` pins the same Mesa commit (the script checks this). License: **unknown / not uniform, see LOCAL-ONLY above.**
- Clones: `third_party/src/panvk-kbase/`, `third_party/src/panvk-kbase-android/` (both gitignored).

Series applied by the script (order = `scripts/apply-patches.sh` for a CSF target), on top of the pinned Mesa commit:

- `common/`: `019-nir-load-attr-pan-io-offset.patch`
- `kbase-common/`: `001`–`006`, `010`, `012`, `014`, `017` patches + `files/` (kbase_kmod.c/.h, UAPI headers)
- `app-loader/`: `001-android-icd-exports.patch` + `files/`
- `csf/`: `007-gpu-queue-kbase.patch`, `009-csif-helper-callsites.patch`
- Single cherry-picked patch from `csf-v11/` (`ZB_EXTRA`, T352): `csf-v11/038-crc-init-kmod-munmap.patch`
  - **What**: replaces raw `os_munmap(cpu_map, pan_kmod_bo_size(mem->bo))` in `src/panfrost/vulkan/panvk_image.c` (`panvk_image_plane_bind_mem` temporary CRC-init mapping) with `pan_kmod_bo_munmap(mem->bo, cpu_map, pan_kmod_bo_size(mem->bo))`.
  - **Why**: raw `os_munmap` tears down the kbase `SAME_VA` GPU virtual mapping, causing CSF faults (`rc=134`) in `vkcube`/GTK clients on Mali-G720 (T345 root cause). No other `csf-v11/` patches are applied.
  - **Source**: `zenithblue-oss/panvk-kbase-android` commit `cf70e02b918e1864cbcd746a7fefa57b96c673ce` (`patches/csf-v11/038-crc-init-kmod-munmap.patch`, MIT per `NOTICE.md` — Mesa-derived patch keeping Mesa's MIT license).

Deliberately skipped: `android/` (bionic AHB/gralloc), `wsi/` (Android swapchain), the rest of `csf-v11/` (G615 arch quirks; the phone is G720 = arch 12 and the pinned tree has no `csf-v12/`). Target device: POCO X7 Pro, Dimensity 8400, Mali-G720 (ai.md). Meson option added by the series: `-Dpanfrost-kmds=panfrost,panthor,kbase`.

## LodOS patches

The script applies `patches/panvk-kbase/*.patch` after the series (sorted order, fails on drift). Glue (glibc vs bionic, cross build) only where the build needs it. Changes here affect Mesa code, not the separately licensed kbase backend.

### `0003-csf-preserve-provoking-vertex-address.patch`

- **What**: keep `fn_addr` as `uint64_t` before passing it to `cs_move64_to()` in the provoking-vertex helper call path.
- **Why**: the kbase GPU virtual address can exceed 32 bits. Truncation makes the CS prefetcher call an unmapped low address and raises CSF translation fault `0xc1`, followed by queue timeout and `VK_ERROR_DEVICE_LOST`.
- **How to reproduce**: on Mali-G720/kbase, run a Zink/PanVK workload that starts a render pass before provoking-vertex mode is known (for example `glmark2-es2-wayland -b build:duration=10.0`); before this patch, the first helper call faults.
- **Reuse**: same one-line correction reported in [DroidDeck issue #9 correction](https://github.com/wonderkast02/panvk-g720-kbase-csf/issues/9#issuecomment-5977983155), adapted to the pinned Mesa source path.
- **Test**: `scripts/build-panvk-kbase-glibc.sh` cross-build passed. The attempt 8 phone run used a library whose SHA-256 matched the rebuilt artifact, but still hit CSF `0xc1` and `VK_ERROR_DEVICE_LOST`; the patch's effect on this T316 workload is not verified.
- **Upstreamable**: yes; the 32-bit temporary truncates an address passed to a 64-bit CS call, independent of kbase.

### `0004-kbase-faultlog.patch`

- **Upstream**: `https://github.com/zenithblue-oss/panvk-kbase-android`, pinned commit `cf70e02b918e1864cbcd746a7fefa57b96c673ce` (kbase backend; license status remains unknown, LOCAL-ONLY).
- **What**: when `PANVK_KBASE_FAULTLOG` is nonempty, log BO alloc/import/mmap/free records to stderr. On fatal CSF group and queue errors, log the exception, sideband, unavailable VA/info as zero, and raw payload bytes.
- **Why**: capture userspace BO address ownership and CSF fatal details on rootless devices where dmesg is unavailable. Reproduce by setting `PANVK_KBASE_FAULTLOG=1` while running the workload that raises the CSF fatal.
- **Test**: `bash scripts/build-panvk-kbase-glibc.sh` (cross-build); `python3 scripts/check-patch-docs.py` (patch documentation check).
- **Upstreamable**: no; diagnostic output and the environment switch are LodOS-specific.

## Reuse scan (2026-11-28, `gh`)

- `theonuverse/panvk-kbase-termux` (MIT): only `LICENSE` and a README ("Documentation incoming"). Nothing to reuse yet.
- `zenithblue-oss/panvk-kbase-android`: used at build time, as above (local-only).
- Upstream Mesa 5a07217 has no kbase backend (`/dev/mali` is absent from the tree); the series adds it.

## Build (resolved, 2026-11-28)

- `CLC requires LLVM` (PanVK ⇒ `with_driver_using_cl`) is solved without a Mesa source change:
  1. Native (x86_64, in rootfs) build dir `build/panvk-kbase-clc-native`: LLVM 19 + SPIRV-LLVM-Translator + clang headers from Debian; builds `mesa_clc`, `vtn_bindgen2`, `panfrost_compile` (`-Dtools=panfrost`).
  2. Cross build uses them: `-Dmesa-clc=system -Dprecomp-compiler=system` (PATH=native tool dirs). Cross build does not link LLVM.
- `precomp-compiler=auto` mixes host `panfrost_compiler` with a build-machine exe in cross builds → configure error; `=system` avoids it.
- The Mesa worktree (`build/panvk-kbase-src/src/`) is reset to the pinned commit and the series is re-applied whenever the series identity or build script changes (`build/panvk-kbase-src/src/.lodos-series-id`).
- Verified 2026-11-28: cross build with the series compiles (986/986 targets), kbase path `/dev/mali%d` present in the `.so`.

## Changes we made to Mesa

None yet (only the kbase series above, applied at build time).

## Next steps

1. T171 (phone): install the `.so` in the guest on a Mali device, probe `/dev/mali0`. Risks: SELinux, kbase UAPI version.
2. Own-written or license-cleared backend (T182 research). Then replace the local-only series.

Wayland WSI platform: enabled (`-Dplatforms=wayland`, T343) on the aarch64 target build so `libvulkan_panfrost.so` exports `VK_KHR_wayland_surface`.

upstreamable: n/a for the series (not LodOS code; license unknown). No LodOS glue patches yet.

## What

No LodOS patches. The build applies the zenithblue kbase series at build time from `third_party/src` (not tracked here); see the sections above.

## Why

glibc aarch64 PanVK with the kbase backend for Mali-G720 (D30, D31).

## Test

Cross build compiles (986/986 targets) and `/dev/mali%d` is present in the `.so` (verified 2026-11-28). Not run on a device yet (T171).

## Upstreamable

n/a. The kbase series is not LodOS code and has no upstream LICENSE; LOCAL-ONLY until license cleared (UPSTREAM.md row `panvk-kbase`).

### `0001-wsi-dmabuf-no-drm.patch`

- **What**: derive the kbase dma-buf WSI capability from `kbase_kmod_supports_dmabuf()` without requiring a DRI3 environment opt-in. The DRI3 option still selects the separate raw-FD transport.
- **Why**: with a usable kbase dma-heap and no DRM render node, PanVK otherwise sets `wsi_device.sw` unless `PANVK_KBASE_DRI3` or `WSI_X11_TERMUX` is set. Wayland then chooses wl_shm immediately and never reaches its linux-dmabuf path.
- **How to reproduce**: use the kbase ICD with an advertised Wayland linux-dmabuf v3 global, leave both opt-ins unset, and inspect swapchain protocol traffic; before this patch the client sends wl_shm requests and no linux-dmabuf requests.
- **Test**: `scripts/build-panvk-kbase-glibc.sh` cross-build; runtime protocol confirmation is T316 phone validation and is not performed by this PC-only task.
- **Upstreamable**: no; upstream Mesa does not include the downstream kbase backend or dma-heap capability hook this patch changes.

### `0002-kbase-need-mmap-import-free.patch`

- **What**: preserve `req.out.gpu_va` for imported `NEED_MMAP` BOs, record `NEED_MMAP` separately from `SAME_VA`, and after unmapping the separate CPU and kbase mappings issue `KBASE_IOCTL_MEM_FREE` for the imported GPU VA. `SAME_VA` imports retain munmap-only teardown.
- **Why**: `kbase_kmod_import_dmabuf()` previously classified `NEED_MMAP` as `SAME_VA` and stored the mmap address as `gpu_va`; `kbase_kmod_bo_free()` then skipped `MEM_FREE`, leaking one GPU VA reservation for each imported buffer, including every zero-copy present frame buffer.
- **Test**: `scripts/build-panvk-kbase-glibc.sh` aarch64 cross-build; compilation is the PC-only validation. No device run.
- **Upstreamable**: yes; this fixes generic kbase dma-buf import VA lifetime handling in zenithblue `panvk-kbase-android` (`cf70e02b918e1864cbcd746a7fefa57b96c673ce`).

### `0005-fd-props-no-import.patch`

- **Source / license**: port of `yo-www/panvk-patches` commit `c8e8b8ca1bb85d9550bb9ec34a932ae91d90ffd7`, patch `patches/kbase-common/014-fd-props-no-import.patch` ([source](https://github.com/yo-www/panvk-patches/commit/c8e8b8ca1bb85d9550bb9ec34a932ae91d90ffd7)). The patch modifies Mesa's `panvk_device_memory.c`, whose SPDX identifier is MIT. The pinned `panvk-kbase-android` `NOTICE.md` says Mesa-derived patches keep Mesa's upstream license.
- **What**: on kbase, retain the no-import kbase property-query path from upstream 014 and validate seekability with `SEEK_CUR`, which does not alter the caller's shared fd offset. Keep the existing import-based path for other backends. The pinned backend series already contains the core no-import logic; this minimal port resolves its overlap and avoids changing the fd offset.
- **Why**: T316's repeated dma-buf property queries can make temporary imports alias one GPU VA; freeing them can tear down PTEs and leave the later real import faulting with `0xc1`. T377 verdict `port-1` identified upstream 014 as addressing that churn. On this stack 014 is already applied by the pinned series, so this port keeps that logic and preserves the fd offset during validation.
- **Test**: `bash scripts/build-panvk-kbase-glibc.sh` cross-build. Runtime confirmation is not part of this PC-only task.
- **Upstreamable**: no; it relies on kbase-specific import assumptions and a downstream-only backend selector.
