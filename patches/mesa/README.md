# Mesa patch

- Upstream: https://gitlab.freedesktop.org/mesa/mesa
- Pinned tag: `mesa-26.2.5`
- Pinned commit: `ddaf85e353442d9d7f192fdcf1823e652e3f2ee3` (peeled tag commit)
- License: MIT (Mesa)
- Reuse reference: https://github.com/localdesktop/localdesktop.github.io/tree/ac6295674cc0a2c437f80d71aab9995521274d28/patches/build-mesa/0001-egl-wayland-zink-kopper-without-render-node.patch (Local Desktop, GPL-3.0-or-later; patch logic adapted)

## 0001-egl-wayland-zink-kopper-without-render-node.patch

- What: `LIBGL_KOPPER_DRI2=1` selects Wayland's swrast/Kopper loader path for forced Zink without requiring a DRM render node; the same no-node EGLDevice handling is applied to X11 and surfaceless initialization.
- Why: Mesa's Wayland DRM path requires render-node feedback. In a rootless guest, the Vulkan ICD is reachable while `/dev/dri` is absent, so the standard EGL initialization falls back or fails before Zink Kopper can use its Vulkan WSI.
- Reproduce: run `MESA_LOADER_DRIVER_OVERRIDE=zink LIBGL_KOPPER_DRI2=1 EGL_PLATFORM=wayland eglinfo -B -p wayland` against a Wayland compositor that advertises no `zwp_linux_dmabuf_v1` feedback, with a functioning Vulkan ICD.
- Tested: Mesa 26.2.5 x86_64 Zink build completed. Runtime via `host_zink_norender.sh` enters patched Wayland EGL and reaches Vulkan device selection, but this runner cannot create a Zink pdev (SwiftShader backend also returns no selectable pdev); the frame/screenshot proof remains pending.
- Upstreamable: yes, candidate. This adds an opt-in path equivalent to the established X11 `LIBGL_KOPPER_DRI2` switch for clients backed by a Vulkan device with no DRM node.

## What

Single patch 0001: honors `LIBGL_KOPPER_DRI2` in Wayland EGL without a DRM render node. Details above.

## Why

Mesa's Wayland DRM path needs render-node feedback; the rootless guest has no `/dev/dri`, so Zink Kopper cannot use its Vulkan WSI.

## Test

Mesa 26.2.5 x86_64 Zink build completes; patched Wayland EGL reaches Vulkan device selection. Frame/screenshot proof is pending (this runner has no selectable Zink pdev). Repro command above.

## Upstreamable

Yes, candidate (UPSTREAM.md row `mesa`): opt-in path equivalent to the existing X11 `LIBGL_KOPPER_DRI2` switch.
