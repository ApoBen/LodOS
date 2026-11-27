# S1 in-process bionic Vulkan wrapper spike (T056)

## Result

Verdict: reject for the current glibc Debian guest. Wrapper glibc dlopen fails with `OSError: liblog.so: cannot open shared object file`. Full diagnostic and build output are in build/T056-vkwrap.log. The wrapper is an Android/bionic Vulkan ICD; the guest Vulkan loader and applications use glibc. A bionic Android shared object is not a drop-in ICD for the guest loader.

## Source and build

Built from leegao/bionic-vulkan-wrapper commit 3abf48704a4d9303967a0811c0dc8ff8567d613b, MIT (Mesa components; bundled dependencies retain their own licenses), using scripts/build-vk-layer.sh and NDK r30. Existing LodOS patches remove non-NDK libcutils dependency and restrict ICD exports. The artifact was staged under /data/local/tmp/lodos and dlopen attempted with Python ctypes inside the trixie proot guest.

## Measurements and blockers

Wrapper vkcube FPS and Zink glxgears FPS are null because the wrapper did not load as a guest ICD. The existing bridge has no headless WSI; Debian vkcube cannot run without a WSI socket. The numeric bridge_vkcube_fps field therefore records the same-device offscreen triangle throughput proxy, not vkcube FPS. The script records the measured value in docs/research/S1-vkwrap.json.json. Missing required extensions were not queried because the wrapper load failed.

## Recommendation

Reject this in-process approach for the current proot/glibc guest. The existing bionic-vulkan-wrapper source is useful on the Android side, but loading it from glibc requires a supported bionic linker/libc compatibility boundary; a raw dlopen cannot supply that boundary. The socket vk-bridge remains the working path. The script cleans up its phone server process on exit.
