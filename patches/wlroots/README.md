# wlroots 0.18.2 LodOS no-DRM GLES/SHM patch

Upstream: https://gitlab.freedesktop.org/wlroots/wlroots/-/tree/0.18.2
Pinned commit: `cda69b696d65a53d5d5e75dfed059a3803e0d700`.

## 0001-lodos-nodrm-gles2-shm-readback.patch

- **What changed:** `LODOS_WLR_NODRM=1` allows GLES2 autocreation without a DRM fd using EGL surfaceless (with EGL platform-device fallback). In this mode the renderer selects SHM render targets, creates texture-backed GLES FBOs for ARGB8888/XRGB8888 SHM buffers, and uses `glReadPixels` to copy rendered pixels into the SHM buffer with stride and vertical-flip handling. The existing Wayland backend SHM import/release path attaches these buffers and reuses them after release. The normal DRM/DMA-BUF path is unchanged when the variable is unset.
- **Why:** wlroots 0.18.2 refuses GLES2 when the nested Wayland backend supplies no DRM fd, and its GLES renderer only accepts DMA-BUF render targets while that backend can expose SHM only. Reproduce with a Wayland nested compositor advertising SHM but no linux-dmabuf, and start a compositor with `LODOS_WLR_NODRM=1 WLR_RENDERER=gles2`.
- **How tested:** built wlroots 0.18.2 with GLES2, Wayland, and headless backends in the PC guest via Meson and Ninja. Patch application is checked against the pristine `build/wlroots-src`. No runtime GPU test was performed; this runner has no `/dev/dri`.
- **Upstreamable:** yes, the surfaceless renderer and SHM render-target/readback support are general wlroots capabilities. The `LODOS_WLR_NODRM` switch is a local opt-in and can be replaced with an upstream configuration mechanism during submission.
