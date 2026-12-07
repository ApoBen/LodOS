# T397: PanVK-kbase tiler heap OOM on GTK4/ngl scroll

Research only: no driver build and no phone run in this task.

## Evidence (T394 a3/a5)

`orch/logs/T394.a3.json` / `T394.a4.json`, GTK4 `gtk4-demo --run=listview_words`
with `GSK_RENDERER=ngl` on `build/panvk-kbase-glibc` (zenithblue kbase series):

```
MESA: error: kbase: CSF group 0 tiler heap OOM notification
MESA: error: kbase: timeout on subqueue 0: seqno 244, ... jobs 246
...
APP_SCROLL_FPS=2 RENDERER=GskGLRenderer
```

The OOM comes ~22 s into the run, at CS job 246, and is followed by every
subqueue timing out. Without `BASE_CSF_TILER_OOM_EXCEPTION_FLAG` kbase
terminates the queue group on a tiler OOM, so the whole queue stalls; that is
the 1-2 FPS, not a normal slow frame. The heap grows because chunks do not
return within a heap generation on kbase (chunk recycling is disabled for
kbase: `csf-v11/098`), so only heap renewal reclaims them.

## Root cause in our tree

The renewal machinery exists in `csf/007` but its trigger is dead:

- `panvk_queue_submit_ioctl_kbase()` (`src/panfrost/vulkan/csf/panvk_vX_gpu_queue.c`)
  renews only when `submit->tiler_work_estimate != 0`, and
- nothing in our tree ever writes that field. `panvk_cmd_buffer.h:600` declares
  `state.tiler_work_estimate`, and `panvk_queue_submit` has the field, but there
  is no `account_tiler_work()` in `panvk_vX_cmd_draw.c`, no sum in
  `panvk_per_arch(CmdExecuteCommands)`, and no accumulation in
  `panvk_queue_submit_init_storage()`. `grep -rn tiler_work_estimate` finds only
  reads.

So `kbase_renew_tiler_heap()` is never called; the heap grows to
`max_chunks = MAX2(64, 200) = 200` chunks x 1 MiB = 200 MiB in one generation
and hits the kernel OOM path. This is an integration gap in the applied series,
not a missing Mesa feature: the build applies `csf/007` (queue side) without
`csf-v11/043` (command-buffer side).

## What upstream / community does

- Mesa upstream has no kbase backend. Its panthor path lets the kernel grow the
  heap (`panthor_heap_grow()`, max from the heap-create ioctl; returns `-ENOMEM`
  at `max_chunks`/allocation failure) and installs the firmware TILER_OOM
  handler from `panvk_vX_cmd_draw.c`; a kernel-side `pan_csf_max_chunks`
  workaround is reported in Mesa issue 16693 (panthor, Mali-G925):
  <https://gitlab.freedesktop.org/mesa/mesa/-/work_items/16693>,
  <https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/panthor/panthor_heap.c>.
  No Mesa commit fixes the kbase OOM (there is no kbase backend upstream).
- zenithblue `csf-v11/043` is the community fix that makes the kbase renewal
  trigger live (`account_tiler_work`: `td_count`, `vertex.count *
  instance.count`, indirect `draw_count * 256`, plus secondary/submit sums).
  It is validated on Mali-G615 / kbase UAPI 1.21, the same kernel family as the
  phone:
  <https://github.com/zenithblue-oss/panvk-kbase-android/blob/599ee72f593b5344feb52e17dbe2226951609182/patches/csf-v11/043-kbase-tiler-heap-renewal.patch>
  (mirror: <https://github.com/yo-www/panvk-patches/blob/main/patches/csf-v11/043-kbase-tiler-heap-renewal.patch>).
- `csf-v11/102/104/107/224` build on 043 (renew without a graphics drain,
  pre-create the next heap, keep retired heaps). Not needed for the OOM fix.
- `jm-v7-wip/0161` is the fallback for a *single* render pass larger than the
  whole heap: one kbase queue group for all subqueues +
  `BASE_CSF_TILER_OOM_EXCEPTION_FLAG` + per-pass `FINISH_FRAGMENT`, so the
  firmware incremental-rendering handler runs instead of group termination.
  Verified on v11/v12 (G615/G720 class), needs `csf-v11/098` (kbase heap ops)
  and the 1.18/1.25 layout probing of `csf-v11/110` to carry `csi_handlers` on
  MediaTek 1.21:
  <https://github.com/zenithblue-oss/panvk-kbase-android/blob/cbb27e854658d30d48db52c2375601a5246530be/patches/jm-v7-wip/0161-panvk-csf-kbase-incremental-rendering-on-tiler-heap-.patch>
- `JimVulkan/mali-panvk` (one group with `nr_queues = PANVK_SUBQUEUE_COUNT`, the
  panthor layout) confirms a shared group works on kbase, but it does not set
  `csi_handlers`, so it does not survive an OOM either:
  <https://github.com/JimVulkan/mali-panvk>.
  `adesyaefull/panvk-kbase-android-g925-release` and the G720 issue
  <https://github.com/wonderkast02/panvk-g720-kbase-csf/issues/9> contain no
  tiler-heap sizing/growth fix.

## Knobs considered

- `max_chunks` (currently 200): raising it only delays the OOM and costs RAM;
  the 0161 notes report that raising the max did not fix sustained workloads
  because chunks are not recycled within a generation.
- `chunk_size` (1 MiB on kbase, already lowered from the 2 MiB DRM default to
  avoid order-9 allocation failure): not the limiter here; the heap reaches the
  chunk limit, it does not fail to allocate.
- OOM flag alone: with one group per subqueue the firmware handler on the
  fragment CS is in another group, so it never runs (0161 investigation in
  `patches/jm-v7-wip/README.md`). Not a small fix.
- `PANVK_KBASE_HEAP_RENEW_*` env only: useless until 043 lands, because the
  outer condition requires a non-zero `tiler_work_estimate`. After 043 the
  defaults (128 submits / 65536 work) can be lowered for this workload.

SEARCHED=zenithblue-oss/panvk-kbase-android (csf-v11 043/098/102/104/107/110/224, jm-v7-wip 0161, README tiler-OOM sections), yo-www/panvk-patches mirror, JimVulkan/mali-panvk, adesyaefull/panvk-kbase-android-g925-release, wonderkast02/panvk-g720-kbase-csf issue 9, Mesa gitlab issue 16693, torvalds/linux panthor_heap.c; T394 a3/a5 logs
UPSTREAM_FIX=none in Mesa upstream (no kbase backend); community fix to port is csf-v11/043 https://github.com/zenithblue-oss/panvk-kbase-android/blob/599ee72f593b5344feb52e17dbe2226951609182/patches/csf-v11/043-kbase-tiler-heap-renewal.patch
OUR_CODE=src/panfrost/vulkan/csf/panvk_vX_gpu_queue.c:panvk_queue_submit_ioctl_kbase
KNOB=PANVK_KBASE_HEAP_RENEW_WORK=65536 default after 043 (drop to 16384 for GTK if the estimate is low), PANVK_KBASE_HEAP_RENEW_INTERVAL=128 (drop to 16 for GTK); max_chunks stays 200
PLAN=1. Patch 0007: port csf-v11/043 - add account_tiler_work() in panvk_vX_cmd_draw.c (get_tiler_desc td_count; panvk_cmd_draw vertex.count*instance.count or indirect draw_count*256), sum secondary cmdbufs in CmdExecuteCommands, and sum cmdbuf estimates into submit->tiler_work_estimate in panvk_queue_submit_init_storage; fix the one hunk context (our tree has a brace-less early return). 2. Build with scripts/build-panvk-kbase-glibc.sh and run scripts/phone-app-scroll.sh with GSK_RENDERER=ngl for >=60 s; pass = no "tiler heap OOM"/subqueue timeout and the FPS sample present. 3. If OOM persists, A/B PANVK_KBASE_HEAP_RENEW_WORK=16384 / RENEW_INTERVAL=16; only if a single pass still exceeds 200 MiB, open a follow-up to port jm-v7-wip/0161 (+098/+110 layout probing).
VERDICT=port csf-v11/043: the renewal gate is present but tiler_work_estimate is never set, so the heap never renews and reaches 200 MiB; 30 lines restore the intended behaviour.
