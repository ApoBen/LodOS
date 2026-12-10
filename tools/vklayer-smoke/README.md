# vklayer-smoke

## What
A phone-side smoke test for `libvulkan_lodos_mali.so`, the LodOS build of the
Mesa "wrapper" Vulkan driver (leegao/bionic-vulkan-wrapper, see
`scripts/build-vk-layer.sh` and `patches/bionic-vulkan-wrapper/`).
`smoke.c` (GPL-3.0-or-later) `dlopen`s the wrapper like an ICD, calls
`vk_icdGetInstanceProcAddr`, creates an instance and a logical device on the
Mali GPU, prints `deviceName`, `apiVersion`, `textureCompressionBC` and the
BC1 format tiling features, then uploads one 4x4 BC1 block (2 red / 2 blue
endpoints), copies the image back to a buffer and verifies the decoded RGBA
pixels; final line is `BC1_DECODE=ok` or `BC1_DECODE=fail` (exit code mirrors
it). `run.sh` drives the whole flow.

## Why
The Mali vendor driver lacks BCn texture compression, so the wrapper adds
compute-based BC1-BC7 decoding (`docs/ARCHITECTURE.md`, Vulkan section). This
probe verifies end-to-end on real hardware that the wrapper loads, enumerates
the Mali device, advertises `textureCompressionBC` and actually decodes BC1
correctly — before relying on it (e.g. for `native/vk-bridge/` or DXVK/vkd3d
stacks). Introduced with T010.

## Build
Done automatically by `run.sh` on the PC (no standalone build step):

    aarch64-linux-android29-clang -O2 -Wall -o build/vk-layer/arm64/vklayer-smoke tools/vklayer-smoke/smoke.c -ldl

If `build/vk-layer/arm64/libvulkan_lodos_mali.so` is missing, `run.sh` first
invokes `scripts/build-vk-layer.sh` (needs NDK, meson, ninja and network).

## Test
    bash tools/vklayer-smoke/run.sh        # no args; serial from $ANDROID_SERIAL or adb
It pushes the lib + binary to `/data/local/tmp/lodos/vk/` on the phone and runs
the smoke test there. Success = `deviceName=.*Mali`, `textureCompressionBC=1`,
`BC1_DECODE=ok`. Needs a connected phone. Used as the acceptance check by
`orch/accept/T010.sh` and `orch/accept/T014.sh` (the latter also checks the
wrapper's exports/deps). Header-comment consistency for `run.sh` is checked by
`orch/accept/T569.sh`.

## Used by
Only the two accept scripts above; nothing in the OS image or app uses this
tool at runtime. The wrapper lib it tests is consumed elsewhere
(`scripts/phone-vkwrap-spike.sh` stages it in the proot guest; the vk-bridge
host server can optionally wrap host Vulkan with it, per
`docs/ARCHITECTURE.md`). No callers were found under `android/app/`.