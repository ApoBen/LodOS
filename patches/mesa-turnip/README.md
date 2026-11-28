# Mesa Turnip Android ICD exports

Upstream: https://gitlab.freedesktop.org/mesa/mesa
Pinned commit: ddaf85e353442d9d7f192fdcf1823e652e3f2ee3 (mesa-26.2.5)

## Patches

- `0001-export-android-icd-symbols.patch`: Export the Vulkan loader ICD entry points alongside Android's `HMI` in the Android version script. The stock map hides them, so the built library cannot be loaded as a Vulkan ICD; reproduce with `llvm-readelf --dyn-syms build/turnip/libvulkan_freedreno.so`. Tested by the T131 acceptance script. LodOS integration fix; generally useful for Android Vulkan ICD builds using this Android symbol map, but submitted as a build-local patch pending upstream review.
