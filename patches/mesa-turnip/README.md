# Mesa Turnip Android ICD exports

Upstream: https://gitlab.freedesktop.org/mesa/mesa
Pinned commit: ddaf85e353442d9d7f192fdcf1823e652e3f2ee3 (mesa-26.2.5)

## Patches

- `0001-export-android-icd-symbols.patch`
  - **What:** exports the Vulkan loader ICD entry points (`vk_icd*`) alongside Android's `HMI` in the Android version script.
  - **Why:** the stock map hides them, so the built library cannot be loaded as a Vulkan ICD (LodOS dlopens it directly, without the Android system loader); reproduce with `llvm-readelf --dyn-syms build/turnip/libvulkan_freedreno.so`.
  - **Test:** T131 acceptance (symbols exported), T137 (Adreno 740 device + memory on tablet).
  - **Upstreamable:** candidate; generally useful for Android Vulkan ICD builds using this symbol map, pending upstream review.

## What

Patch 0001 exports the `vk_icd*` entry points alongside `HMI` in the Android version script.

## Why

The stock map hides them, so the built library cannot be loaded as a Vulkan ICD when dlopened directly by LodOS.

## Test

T131 acceptance (symbols exported); T137 on Adreno 740 (tablet) for device and memory checks.

## Upstreamable

Candidate, status maybe: check upstream Android build intent before a PR (UPSTREAM.md row `mesa (turnip)`).
