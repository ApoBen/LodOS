# bionic-vulkan-wrapper patches

- Upstream: https://github.com/leegao/bionic-vulkan-wrapper
- Pinned commit: `3abf487` (wrapper HEAD used for the LodOS build)
- License: MIT

## 0001-lodos-android-mali-build.patch

What: Makes libdrm optional for Android builds and omits display WSI sources when libdrm is unavailable; adds the wrapper stub needed when libadrenotools is not linked, excludes unavailable X11 surface types from generated wrappers, and includes `<fcntl.h>` for required declarations.
Why: The Android Mali build targets a regular NDK environment without libdrm, X11, or libadrenotools. Requiring those dependencies or generating unavailable surface types prevents the wrapper from building.
Test: Applied to the pinned source and built with NDK r30 for aarch64 Android. T010's device smoke test found the Mali-G720, reported BC texture compression, and decoded a BC1 texture successfully (`BC1_DECODE=ok`).
Upstreamable: no; the stub and build guards are specific to LodOS's Android Mali configuration and its disabled custom-driver loading path.

## 0002-lodos-no-cutils-icd-exports.patch

What: Replaces the `cutils` stub library dependency with a local static implementation of `property_get` and disabled atrace functions, then applies a version script and archive exclusions so the wrapper exports only `vk_icd*` entry points.
Why: `libcutils.so` is not available to ordinary Android app linker namespaces, so its `DT_NEEDED` entry prevents loading the wrapper in an app. Exporting unrelated internal symbols can also collide with other libraries in the process.
Test: Applied with 0001 to a pristine source tree and built for Android. T014 acceptance passed: `readelf -d` showed only NDK dependencies, the library exported the three required `vk_icd*` symbols, and the phone BC1 decode smoke check passed.
Upstreamable: yes; removing the non-NDK `libcutils.so` dependency and limiting exports address general Android app loading and symbol visibility issues, subject to upstream's preferred implementation and export policy.

## What

Two LodOS patches: 0001 makes libdrm optional and drops unavailable surface types; 0002 replaces the non-NDK `libcutils` dependency and exports only `vk_icd*`. Details per patch above.

## Why

Ordinary Android app linker namespaces cannot load `libcutils.so`, and unrelated exports collide with other libraries in the process.

## Test

0001: NDK r30 aarch64 build; T010 device smoke test (Mali-G720, `BC1_DECODE=ok`). 0002: T014 acceptance (`readelf -d` NDK-only deps, three `vk_icd*` exports) plus the phone BC1 check.

## Upstreamable

0001: no (LodOS Android Mali build and disabled custom-driver path). 0002: yes (tracked in UPSTREAM.md; issue draft `ISSUE-draft-cutils.md`).
