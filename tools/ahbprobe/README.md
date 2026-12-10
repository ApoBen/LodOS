# tools/ahbprobe

## What
Single-file C probe (`ahbprobe.c`) for the POCO X7 Pro (Android, aarch64). It runs as the
adb shell uid and emits one JSON document (argv[1] path or stdout) covering:
- AHardwareBuffer allocation for several formats/usages (RGBA8, BGRA8-as-format-5, RGBX8, 565, RGBA16F);
- `AHardwareBuffer_getNativeHandle` fd layout (`/proc/self/fd` readlinks + fdinfo `exp_name`), so
  which native_handle slot is the real dmabuf;
- `/dev/dma_heap` enumeration + openability, legacy `/dev/ion`;
- Vulkan via `dlopen("libvulkan.so")`: AHB import (`image_rgba8_ahb`), magenta clear + CPU
  readback, Vk→AHB export (`export_vk_to_ahb`), `vkGetMemoryFdKHR` for OPAQUE_FD/DMA_BUF, and
  dma_heap dmabuf → `VkBuffer` import (`dma_heap_import`); summary keys `vk_ahb_import`,
  `vk_ext_dma_buf`, `vk_memory_fd` (legend: `VkResult` codes, 99 = not attempted).

## Why
Recorded the device ground truth for zero-copy AHB/dmabuf sharing (ai.md R11, T009): on this
Mali vendor driver `vkGetMemoryFdKHR(DMA_BUF)` returns SUCCESS with `fd = -1` (import-only), and
gralloc puts `anon_inode:gralloc_extra` at `native_handle_t->data[0]` while the real dmabuf is
`data[1]`. Results are written up in `docs/research/ahb-dmabuf.md` (raw JSON next to it).

## Build
PC side, needs Android NDK r30 (`orch/env.sh`): `sh tools/ahbprobe/build.sh` — compiles with
`aarch64-linux-android29-clang -O2`, links `-landroid -ldl` (Vulkan is dlopened, not linked),
outputs `tools/ahbprobe/ahbprobe` in this directory.

## Test
`sh tools/ahbprobe/run.sh` (needs phone): pushes the binary to `/data/local/tmp/lodos/`, runs it
as shell uid, pulls the JSON to `docs/research/ahb-dmabuf.json` and validates it with
`python3 -m json.tool`. App-uid (untrusted_app) behavior is not covered by this probe — the
JSON `note` field says so; T009 NOTES in `orch/tasks/T009.md` record that dma_heap was later
verified at app uid separately.

## Used by
- `orch/accept/T009.sh` — runs build.sh + run.sh as the T009 acceptance check.
- `docs/research/ahb-dmabuf.md` — write-up based on this probe's output;
  `docs/TROUBLESHOOTING.md` / `docs/TROUBLESHOOTING.tr.md` cite it for verifying the
  R11 native_handle indices.
- `docs/design/wsi-ahb-export.md` — planned cross-process probe extension (T220-2).
- Listed in `docs/ARCHITECTURE.md` (probes) and `docs/LICENSE-AUDIT.md` (GPL-3.0-or-later).
- No callers in scripts/ or android/app (grep of the repo finds none).