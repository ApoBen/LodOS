# vkprobe

## What
A tiny C program (`tools/vkprobe/vkprobe.c`, GPL-3.0-or-later) that dumps the
Vulkan capabilities of a device as JSON. It `dlopen`s `libvulkan.so` (no link-time
dependency, no layers) and queries: instance version + extensions, per physical
device: apiVersion/driver info (via VK_KHR_driver_properties when present),
device extensions, features for Vulkan 1.0/1.1/1.2/1.3 + VK_EXT_robustness2
(when present), all `VkPhysicalDeviceLimits`, memory heaps/types, queue families,
and a fixed list of ~30 texture/depth formats (tiling feature bits + sampled flag).
Output goes to the file given as argv[1], or stdout. No app code beyond this tool;
nothing here is used at runtime by the OS image.

## Why
To answer, with data instead of guesses, what the phone's GPU driver actually
supports — specifically for the DXVK/vkd3d-proton-on-Mali questions (missing
BCn texture compression, VK_EXT_robustness2, clip distances, etc.). The result
for the POCO X7 Pro (Mali-G720 MC7, vendor driver) is summarized in
`docs/research/mali-g720-vk.md` and stored raw as `docs/research/mali-g720-vk.json`.

## Build
On the PC (no phone needed), with NDK paths from `orch/env.sh`:

    tools/vkprobe/build.sh

It compiles `tools/vkprobe/vkprobe.c` with `aarch64-linux-android29-clang`
(API 29+, `-O2 -Wall -Wextra`) to `tools/vkprobe/vkprobe` (aarch64 Android ELF,
gitignored).

## Test
Run it on the phone (needs adb + a built binary):

    tools/vkprobe/run.sh

It pushes the binary to `/data/local/tmp/lodos/`, runs it there, pulls the JSON
to `docs/research/mali-g720-vk.json` and validates it with `python3 -m json.tool`
(prints `json ok`). Serial comes from `$ADB_SERIAL`/`$ANDROID_SERIAL` or
`adb get-serialno`. The checked-in JSON is consumed by `tools/vk-gap.py`
(see `scripts/selftest.sh`, `scripts/phone-venus-spike.sh`,
`orch/accept/T219.sh`, `orch/accept/T206.sh`).

## Used by
- `docs/research/mali-g720-vk.md` — human summary derived from the JSON dump.
- `scripts/selftest.sh` and `scripts/phone-venus-spike.sh` — feed
  `docs/research/mali-g720-vk.json` into `tools/vk-gap.py` against
  `data/vk-requirements/dxvk-2.7.1.json` and `data/vk-requirements/vkd3d-proton-3.1.json`.
- `orch/accept/T219.sh`, `orch/accept/T206.sh` — accept scripts running the same
  vk-gap comparison; `orch/accept/T570.sh` checks these two scripts' shell syntax.
- `docs/ARCHITECTURE.md` lists `tools/vkprobe/` among the standalone developer probes.

No caller inside `android/app/` uses vkprobe; it is a PC/phone developer tool only.