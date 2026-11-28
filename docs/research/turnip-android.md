# Turnip Android arm64 build

## Source and configuration

The build uses upstream Mesa `mesa-26.2.5`, commit
`ddaf85e353442d9d7f192fdcf1823e652e3f2ee3`, from
`https://gitlab.freedesktop.org/mesa/mesa`. The clean source checkout lives at
`third_party/src/mesa-turnip`; the separate `mesa-kopper` tree has local changes
and is not modified by this build.

Run `scripts/build-turnip-android.sh`. It uses Android NDK r30 at
`~/development/android/ndk/30.0.16248370` (or `ANDROID_NDK_HOME`) and API 29,
with the repository cross file `scripts/cross/android-arm64.ini`. The build is
release, Android stub enabled, Vulkan `freedreno` only, KGSL KMD only, with
Gallium and OpenGL/EGL disabled. Mesa's KGSL path provides the Android
Adreno 7xx userspace route; this is a build artifact, not a runtime validation
on a tablet.

The script stages `build/turnip/libvulkan_freedreno.so` and a colocated
`freedreno_icd.json`. Meson/Ninja and the required host build dependencies must
be installed. Initial source retrieval requires network access. The build uses
the vendored Mesa subprojects pinned by that Mesa release when Meson requires
them.

## Loading

For a Vulkan loader that supports ICD manifests, put the library and manifest
in an app-readable directory and set `VK_ICD_FILENAMES` to the manifest path
before starting the Vulkan client. The manifest's relative library name resolves
beside the JSON file. In the eventual app integration, the app can instead
`dlopen` the library directly with an adrenotools-style Android loader, provided
its dependencies and driver search paths are also available to the app process.

This pure-PC cross-build does not prove that a tablet kernel exposes compatible
KGSL interfaces, nor that the app packages every required shared library.
