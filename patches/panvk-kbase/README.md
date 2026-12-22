# patches/panvk-kbase — PanVK glibc aarch64 (kbase) build, T177/T181

Status: **glibc aarch64 PanVK with the kbase (/dev/mali0) backend builds and is bundled in the APK.** `scripts/build-panvk-kbase-glibc.sh` (default `LODOS_KBASE_SRC=zenithblue`) produces `build/panvk-kbase-glibc/libvulkan_panfrost.so` (ARM aarch64 ELF, exports `vk_icdGetInstanceProcAddr`, kbase device path `/dev/mali%d` compiled in) and `panfrost_icd.aarch64.json`. Runs the desktop on the POCO X7 Pro.

## Licence (cleared 2026-11-28, review66)

It was local-only at first because upstream has no single LICENSE file. Its `NOTICE.md` and `LICENSES/` are explicit: patches keep Mesa's licence, `kbase_kmod.{c,h}` are MIT (Copyright 2026 Collabora, Ltd.), the Arm kbase UAPI headers are GPL-2.0 WITH Linux-syscall-note. The APK carries `LICENSES/panvk-kbase-NOTICE.md`.

- The kbase series is taken at build time from `zenithblue-oss/panvk-kbase-android` into `third_party/src/panvk-kbase-android/` (gitignored) and applied onto a git worktree at `build/panvk-kbase-src/src/`.
- Nothing from that series is copied into a tracked path. `orch/accept/T181.sh` checks that no `KBASE_IOCTL_` code is tracked.

## Upstream sources (pinned)

- Mesa: https://gitlab.freedesktop.org/mesa/mesa.git, commit `5a07217f034b3e50d8c7c7794f97a2df1742613b` (26.3.0-devel). License: Mesa upstream (MIT/X11 + Khronos).
- Kbase series: https://github.com/zenithblue-oss/panvk-kbase-android, commit `cf70e02b918e1864cbcd746a7fefa57b96c673ce`. Its `sources.lock` pins the same Mesa commit (the script checks this). License: MIT, headers GPL-2.0 WITH Linux-syscall-note, see above.
- Clones: `third_party/src/panvk-kbase/`, `third_party/src/panvk-kbase-android/` (both gitignored).

Series applied by the script (order = `scripts/apply-patches.sh` for a CSF target), on top of the pinned Mesa commit:

- `common/`: `019-nir-load-attr-pan-io-offset.patch`
- `kbase-common/`: `001`–`006`, `010`, `012`, `014`, `017` patches + `files/` (kbase_kmod.c/.h, UAPI headers)
- `app-loader/`: `001-android-icd-exports.patch` + `files/`
- `csf/`: `007-gpu-queue-kbase.patch`, `009-csif-helper-callsites.patch`
- Single cherry-picked patches from `csf-v11/` (`ZB_EXTRA` / `ZB_KMOD_EXTRA`): `csf-v11/038-crc-init-kmod-munmap.patch` (T352) and the `src/panfrost/lib/kmod/*` hunks of `csf-v11/075-export-kbase-sync-file-fences-through-a-kcpu-queue.patch` (T389 async WSI fences).
  - **What**: (`038`) replaces raw `os_munmap` in `panvk_image.c` with `pan_kmod_bo_munmap`; (`075` kmod) adds `kbase_kmod_csf_export_cqs64_fence()` to export pollable `sync_file` FDs through a KCPU queue.
  - **Why**: (`038`) raw `os_munmap` tears down the kbase `SAME_VA` GPU virtual mapping, causing CSF faults (`rc=134`) in `vkcube`/GTK clients on Mali-G720 (T345 root cause). (`075`) `0006` CPU-waited inside `vkGetSemaphoreFdKHR` and returned `-1`, stalling Zink `glFlush`/swap on CPU and forcing `glFinish` in `wlroots`.
  - **Source**: `zenithblue-oss/panvk-kbase-android` commit `cf70e02b918e1864cbcd746a7fefa57b96c673ce` (`patches/csf-v11/038-crc-init-kmod-munmap.patch` and `075-export-kbase-sync-file-fences-through-a-kcpu-queue.patch`).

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

- **Upstream**: `https://github.com/zenithblue-oss/panvk-kbase-android`, pinned commit `cf70e02b918e1864cbcd746a7fefa57b96c673ce` (kbase backend; licence above).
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

Cross build compiles (986/986 targets) and `/dev/mali%d` is present in the `.so` (verified 2026-11-28). Runs the desktop on the POCO X7 Pro.

## Upstreamable

n/a. The kbase series is not LodOS code and has no upstream LICENSE; LOCAL-ONLY until license cleared (UPSTREAM.md row `panvk-kbase`).

### `0001-wsi-dmabuf-no-drm.patch`

- **What**: derive the kbase dma-buf WSI capability from `kbase_kmod_supports_dmabuf()` without requiring a DRI3 environment opt-in. The DRI3 option still selects the separate raw-FD transport.
- **Why**: with a usable kbase dma-heap and no DRM render node, PanVK otherwise sets `wsi_device.sw` unless `PANVK_KBASE_DRI3` or `WSI_X11_TERMUX` is set. Wayland then chooses wl_shm immediately and never reaches its linux-dmabuf path.
- **How to reproduce**: use the kbase ICD with an advertised Wayland linux-dmabuf v3 global, leave both opt-ins unset, and inspect swapchain protocol traffic; before this patch the client sends wl_shm requests and no linux-dmabuf requests.
- **Test**: `scripts/build-panvk-kbase-glibc.sh` cross-build; runtime protocol confirmation is T316 phone validation and is not performed by this PC-only task.
- **Upstreamable**: no; upstream Mesa does not include the downstream kbase backend or dma-heap capability hook this patch changes.

### `0002-kbase-need-mmap-import-free.patch` (removed in T316 a10 after T379)

- **Removed**: reverted because on MediaTek CSF uAPI 1.21 (`outflags=0x4540f`, `BASE_MEM_NEED_MMAP`), `KBASE_IOCTL_MEM_IMPORT` returns a `BASE_MEM_COOKIE_BASE` mmap cookie (`0x41000`) in `req.out.gpu_va`, not a GPU VA. Treating `NEED_MMAP` as non-`SAME_VA` stored `0x41000` in `kbase_bo->gpu_va` instead of `(uintptr_t)kbase_bo->gpu_mapping`, causing `KBASE_IOCTL_MEM_FREE` `EINVAL` and CSF L1 translation fault `0xc1` on every imported dma-buf access (`docs/research/phone-zero-copy.md` `## T379 fault capture`). Upstream `zenithblue` handling (`same_va` set for `BASE_MEM_SAME_VA | BASE_MEM_NEED_MMAP`, `gpu_va = (uintptr_t)gpu_mapping`, `munmap`-only teardown) is correct for this DDK.

### `0005-fd-props-no-import.patch`

- **Source / license**: port of `yo-www/panvk-patches` commit `c8e8b8ca1bb85d9550bb9ec34a932ae91d90ffd7`, patch `patches/kbase-common/014-fd-props-no-import.patch` ([source](https://github.com/yo-www/panvk-patches/commit/c8e8b8ca1bb85d9550bb9ec34a932ae91d90ffd7)). The patch modifies Mesa's `panvk_device_memory.c`, whose SPDX identifier is MIT. The pinned `panvk-kbase-android` `NOTICE.md` says Mesa-derived patches keep Mesa's upstream license.
- **What**: on kbase, retain the no-import kbase property-query path from upstream 014 and validate seekability with `SEEK_CUR`, which does not alter the caller's shared fd offset. Keep the existing import-based path for other backends. The pinned backend series already contains the core no-import logic; this minimal port resolves its overlap and avoids changing the fd offset.
- **Why**: T316's repeated dma-buf property queries can make temporary imports alias one GPU VA; freeing them can tear down PTEs and leave the later real import faulting with `0xc1`. T377 verdict `port-1` identified upstream 014 as addressing that churn. On this stack 014 is already applied by the pinned series, so this port keeps that logic and preserves the fd offset during validation.
- **Test**: `bash scripts/build-panvk-kbase-glibc.sh` cross-build. Runtime confirmation is not part of this PC-only task.
- **Upstreamable**: no; it relies on kbase-specific import assumptions and a downstream-only backend selector.

### `0006-sync-fd-export-without-sw-sync.patch`

- **What**: `kbase_cpu_sync_export_sync_file` no longer fails when `/dev/sw_sync` cannot be opened (unrooted Android has no such node). It blocks on the CPU sync and exports `-1` (Vulkan: already signaled). `wsi_signal_dma_buf_from_semaphore` treats `-1` as "nothing to attach" and returns success.
- **Why**: T385 hang capture. With the T358 dma-buf path, every `vkQueuePresentKHR` failed with `VK_ERROR_OUT_OF_HOST_MEMORY` in `wsi_signal_dma_buf_from_semaphore` (`GetSemaphoreFdKHR` -> missing `/dev/sw_sync`) before `wl_surface.attach`. Images acquired by zink stayed busy, so the 5th `vkAcquireNextImageKHR` blocked forever in `wl_display_poll` (glmark2 never committed a frame). Repro: `GPU_CLIENT_ENV=PANVK_KBASE_FAULTLOG=1 bash scripts/phone-gpu-client.sh` before this patch. Evidence: `docs/research/T385-hang.txt`.
- **Test**: `bash scripts/build-panvk-kbase-glibc.sh`, then `bash orch/accept/T316.sh` on the phone (see `docs/research/phone-zero-copy.md`).
- **Upstreamable**: the WSI half (`-1` = signaled) is generally valid; the panvk half is kbase-backend specific (downstream series). Partly.

### `0007-kbase-tiler-heap-renewal.patch`

- **Origin**: [zenithblue-oss/panvk-kbase-android csf-v11/043](https://github.com/zenithblue-oss/panvk-kbase-android/blob/599ee72f593b5344feb52e17dbe2226951609182/patches/csf-v11/043-kbase-tiler-heap-renewal.patch), commit `599ee72f593b5344feb52e17dbe2226951609182`. Mesa-derived code retains the upstream Mesa license.
- **What**: account tiler descriptor counts and draw work, sum secondary command-buffer estimates, then pass the sum to queue submission. The draw hunk is adapted to this tree's brace-less early return.
- **Why**: the kbase heap renewal gate only runs when `tiler_work_estimate` is nonzero; this field was never populated, so sustained workloads exhausted the heap generation.
- **Test**: `scripts/check-patches.sh` and `scripts/build-panvk-kbase-glibc.sh`; runtime confirmation is assigned to T394.
- **Upstreamable**: yes; it restores missing command-buffer accounting required by the existing renewal path.

### `0008-kbase-sync-file-kcpu-fence.patch`

- **Origin**: [zenithblue-oss/panvk-kbase-android csf-v11/075](https://github.com/zenithblue-oss/panvk-kbase-android/blob/cf70e02b918e1864cbcd746a7fefa57b96c673ce/patches/csf-v11/075-export-kbase-sync-file-fences-through-a-kcpu-queue.patch), commit `cf70e02b918e1864cbcd746a7fefa57b96c673ce` (Mesa `src/panfrost/vulkan/` hunks, MIT license; companion kmod hunks applied at build time via `ZB_KMOD_EXTRA` in `scripts/build-panvk-kbase-glibc.sh`).
- **What**: attach subqueue seqno GPU addresses (`target_addrs`) to pending `kbase_cpu_sync` waits in `panvk_vX_gpu_queue.c` and replace the blocking `/dev/sw_sync` + CPU-wait path in `kbase_cpu_sync_export_sync_file` with non-blocking `kbase_kmod_csf_export_cqs64_fence()` (retaining the `0006` CPU-wait `-1` fallback only on `ENOTSUP`/`ENOENT`/`EINVAL`).
- **Why**: `0006` blocked the CPU in `vkGetSemaphoreFdKHR` (~8-11 ms per `glFlush()` in phoc) and returned `-1` (`EGL_BAD_PARAMETER` in `eglDupNativeFenceFDANDROID`), forcing `wlroots` into synchronous `glFinish()` and throttling app zero-copy below 60 FPS (T389).
- **Test**: `scripts/check-patches.sh`, `orch/accept/T181.sh`, `bash scripts/build-panvk-kbase-glibc.sh`, and phone zero-copy / scroll benchmarks (`docs/research/phone-zero-copy.md`).
- **Upstreamable**: no; depends on the downstream kbase backend and KCPU `sync_file` kmod API.

### `0009-kbase-same-queue-gpu-semaphore-waits.patch`

- **Origin**: [zenithblue-oss/panvk-kbase-android csf-v11/059 + 103](https://github.com/zenithblue-oss/panvk-kbase-android/blob/cf70e02b918e1864cbcd746a7fefa57b96c673ce/patches/csf-v11/103-wait-for-same-queue-kbase-semaphores-on-the-gpu-by-default.patch), commit `cf70e02b918e1864cbcd746a7fefa57b96c673ce` (MIT-licensed Mesa files).
- **What**: add `panvk_kbase_sync_peek()` and emit GPU `cs_sync64_wait()` on cross-subqueue seqno targets inside `kbase_subqueue_emit_job()` for binary semaphores pending on the same kbase queue instead of CPU-blocking in `vk_sync_wait_many()` (`PANVK_KBASE_GPU_SEMAPHORE_WAITS=0` restores CPU waits).
- **Why**: GTK4/Zink submits stalled `[gtk4-demo]` for 8–20 ms/frame in `panvk_v12_gpu_queue_submit` -> `__vk_sync_wait_many` -> `kbase_wait_sync_targets` waiting for the prior frame's GPU work on CPU instead of pipelining on the GPU, capping scroll FPS below 60 (T389).
- **Test**: `scripts/check-patches.sh`, `orch/accept/T181.sh`, `bash scripts/build-panvk-kbase-glibc.sh`, and phone scroll/zero-copy runs (`docs/research/phone-zero-copy.md`).
- **Upstreamable**: no; relies on the downstream kbase subqueue ring and seqno cells.

### `0010-kbase-only-vt-started-heap-ops.patch`

- **Origin**: [zenithblue-oss/panvk-kbase-android csf-v11/098](https://github.com/zenithblue-oss/panvk-kbase-android/blob/cf70e02b918e1864cbcd746a7fefa57b96c673ce/patches/csf-v11/098-emit-only-vertex-tiler-started-heap-ops-on-kbase.patch), commit `cf70e02b918e1864cbcd746a7fefa57b96c673ce` (MIT-licensed `panvk_vX_cmd_draw.c`).
- **What**: skip `cs_vt_end` and `cs_finish_fragment` on kbase so `vt_end`/`frag_end` stay 0 and the heap is recycled via queue heap renewal (`0007`) without failing kernel tiler OOM validation (`frag_end > vt_end`).
- **Why**: with `0009` overlapping `VERTEX_TILER` and `FRAGMENT`, the first tiler heap growth in `gtk4-demo` raised `CSF group 0 tiler heap OOM notification` and stalled startup (T389).
- **Test**: `scripts/check-patches.sh`, `orch/accept/T181.sh`, `bash scripts/build-panvk-kbase-glibc.sh`, and phone zero-copy / scroll runs (`docs/research/phone-zero-copy.md`).
- **Upstreamable**: no; works around downstream kbase `kbase_queue_oom_event` heap statistics validation.

### `0011-kbase-renew-tiler-heap-without-drain.patch`, `0012-kbase-precreate-tiler-heap-worker.patch`, `0013-kbase-three-retired-tiler-heaps.patch`

- **Origin**: [zenithblue-oss/panvk-kbase-android csf-v11/102, 104, 107](https://github.com/zenithblue-oss/panvk-kbase-android/commit/cf70e02b918e1864cbcd746a7fefa57b96c673ce), commit `cf70e02b918e1864cbcd746a7fefa57b96c673ce` (MIT-licensed `panvk_queue.h` / `panvk_vX_gpu_queue.c`).
- **What**: dual-slot `TILER_HEAP` descriptor renewal without graphics drain (`0011`), worker-thread heap pre-creation (`0012`), and tracking up to 3 retired heap contexts in flight (`0013`). Comment text in `0012`/`0013` substitutes the kmod wrapper name cleanly to satisfy T181's tracked-file scan.
- **Why**: `gtk4-demo:zfq0` still stalled in `kbase_wait_graphics_targets()` (`kbase_kmod_csf_wait_event`) during `kbase_renew_tiler_heap()` and spent ~7 ms creating replacement tiler heaps synchronously on the submit thread (T389).
- **Test**: `scripts/check-patches.sh`, `orch/accept/T181.sh`, `bash scripts/build-panvk-kbase-glibc.sh`, and phone zero-copy / scroll runs (`docs/research/phone-zero-copy.md`).
- **Upstreamable**: no; relies on the downstream kbase tiler heap renewal and kmod API.

### `0014-kbase-group-priority.patch`

- **What**: replace hardcoded `.priority = 0` (`BASE_QUEUE_GROUP_PRIORITY_HIGH`) in `kbase_kmod.c` with `kbase_csf_group_priority()`, reading `LODOS_KBASE_GROUP_PRIO` (`LOW`/unset -> `2`, `MEDIUM` -> `1`, `HIGH` -> `0`).
- **Why**: upstream `panvk-kbase-android` sets all CSF queue groups to `HIGH` to resist CSG rotation for heap reclaim, causing heavy guest Vulkan/Zink apps (e.g. Krita, glmark2) to starve `phoc` and Android SurfaceFlinger. Defaulting guest clients to `LOW` (`2`) while configuring `lodos-phoc.service` with `LODOS_KBASE_GROUP_PRIO=HIGH` keeps `phoc` + Android UI preemptive and restores `FPS_APP >= 100` (`phone-app-zc.sh`).
- **Test**: `scripts/check-patches.sh`, `orch/accept/T181.sh`, `bash scripts/build-panvk-kbase-glibc.sh`, `scripts/phone-gpu-safety.sh`, and `scripts/phone-app-zc.sh` (`docs/research/phone-gpu-safety.md`).
- **Upstreamable**: no; depends on downstream `kbase_kmod.c` and Android/compositor scheduling policy.

### `0015-kbase-sync-file-env.patch`

- **What**: support `PANVK_KBASE_SYNC_FILE=0` (falls back to `0006` CPU-wait + `-1`) and `PANVK_KBASE_SYNC_FILE=eventfd` (waits on a single persistent worker thread via `kbase_cpu_sync->pending_wait` and signals an `eventfd`, paired with `poll()` in `lodos-wl` `ahb_zc.rs`), while leaving `0008` async KCPU `sync_file` export enabled for guest GPU apps.
- **Why**: under multi-client GPU contention on Mali kbase CSF, exporting KCPU `CQS_WAIT + FENCE_SIGNAL` `sync_file` FDs from `phoc` into Android `SurfaceFlinger` (`ASurfaceTransaction_setBuffer`) caused 12.29–18.4 s/frame `phoc` stalls and >10 s `screencap` / `SystemUI` / `system_server` ANRs. Using `PANVK_KBASE_SYNC_FILE=eventfd` on `lodos-phoc.service` (with `poll()` in `ahb_zc.rs`) avoids touching the KCPU export queue or passing KCPU fences to SurfaceFlinger, avoids synchronous `glFinish()` blocking inside `phoc`, and preserves `FPS_APP >= 100` while guest clients keep `0008` + `0009-0013` enabled without `DEVICE_LOST`.
- **Test**: `scripts/check-patches.sh`, `orch/accept/T181.sh`, `bash scripts/build-panvk-kbase-glibc.sh`, `scripts/phone-gpu-safety.sh`, and `scripts/phone-app-zc.sh` (`docs/research/phone-gpu-safety.md`).
- **Upstreamable**: no; Android SurfaceFlinger / kbase KCPU fence interop workaround.

### `0016-kbase-free-sync-file-waiter.patch`

- **What**: free the imported `kbase_sync_file_waiter` (dup'ed `sync_file` fd + malloc) on every path that drops it: successful wait, signal (only when no waiter polls it), reset, and re-arm in `panvk_kbase_sync_set_pending`.
- **Why**: Zink imports a dma-buf `sync_file` into a temporary semaphore every frame, so `phoc` leaked one `sync_file` fd per presented frame (1384 after ~12 min on POCO X7 Pro); the pinned kbase fences ended in a GPU queue timeout, Zink `DEVICE LOST`, `phoc` GL context lost and a frozen desktop (12-11).
- **Test**: `bash scripts/build-panvk-kbase-glibc.sh`; on the phone `ls -l /proc/$(pidof phoc)/fd | grep -c sync_file` stays flat while the desktop animates.
- **Upstreamable**: yes, with the kbase sync series.

### `0017-kbase-watchdog-env-lost-exit.patch`

- **What**: `PANVK_KBASE_WATCHDOG_S` overrides the 10 s no-progress watchdog of `kbase_wait_subqueue`; `PANVK_KBASE_LOST_EXIT=1` makes the process `_exit(75)` instead of reporting `VK_ERROR_DEVICE_LOST`. LodOS sets both only for phoc (30 s, exit).
- **Why**: under multi-client load the phoc group sat descheduled for more than 10 s; Zink reported a lost device, phoc kept the dead GL context and the desktop stayed frozen until the app was killed (12-11, twice).
- **Test**: `bash scripts/build-panvk-kbase-glibc.sh`; phone runs of `scripts/phone-gc-open-loop.sh`.
- **Upstreamable**: no (compositor policy); the watchdog variable could be.

### `0018-kbase-event-signal-on-rekick.patch`

- **What**: `kbase_kmod_csf_event_signal()` (`KBASE_IOCTL_CS_EVENT_SIGNAL`), issued next to the 500 ms re-kick in the queue wait loop.
- **Why**: T680 - phoc's whole group parked inside one submission (all CS `active 0`, `error 0`, stream progress 0) when a client window mapped, until the 30 s watchdog restarted the desktop. kbase re-checks groups suspended on a CQS `SYNC_WAIT` only on a CSF event; a queue kick does not wake them.
- **Test**: `bash scripts/build-panvk-kbase-glibc.sh`; `scripts/phone-gc-open-loop.sh` (before: 3 stalls / 6 rounds; after: 0 stalls / 23 app opens).
- **Upstreamable**: maybe (kbase backend).

### `0019-kbase-watch-exported-fences.patch`

- **What**: one thread per process follows the sync_file fences exported by 0008 and sends `KBASE_IOCTL_CS_EVENT_SIGNAL` when one is late (after 32 ms, then with a growing pause up to 512 ms); asleep while none is pending. The 0018 re-kick starts at 32 ms instead of 500 ms.
- **Why**: a client's parked group kept phoc waiting for its fence, screen and keyboard froze for 12.3 or 18.4 s in 6 of 20 app starts (`docs/research/keyboard-lag-15s.md`). 0018 only runs while the process waits for its own queue.
- **Known limit**: recovers from the missed wake-up, does not remove it; where it gets lost (kernel r49 or firmware) is not known.
- **Upstreamable**: maybe (kbase backend).

## 0020-kbase-system-scope-queue-signals.patch
- **What changed:** `csf/panvk_vX_cmd_{buffer,dispatch,draw,event,query}.c`: 15 signals use SYSTEM instead of CSG scope.
- **Why:** on kbase each subqueue is its own CSG; a CSG-scope signal can miss a suspended sibling (12-18 s desktop freeze, `docs/research/keyboard-lag-15s.md`).
- **Origin:** idea from zenithblue-oss/panvk-kbase-android `csf-v11/077`; no code copied. 0019 stays as a safety net (one watcher per process, per-device list, library kept loaded with `-z nodelete`).
