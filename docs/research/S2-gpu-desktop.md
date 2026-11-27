# S2: PC GPU desktop path

## Stack and current result

The runner builds Mesa 26.2.5 inside the Debian trixie PC guest with only the
Zink Gallium driver, EGL and GLES enabled. Its EGL Wayland loader includes the
T067 Kopper patch. The guest ICD JSON points at the LodOS Vulkan client library;
`vkb_server` loads the host Vulkan ICD and forwards calls over a unique abstract
socket. The no-dmabuf `lodos-wl` headless compositor provides the guest EGL
client's Wayland connection.

`scripts/pc-phosh-gpu.sh` captures phosh through the established PC pixman
desktop flow, then probes the Zink renderer on the no-dmabuf Wayland socket.
The phosh image is `docs/screens/T073-phosh-gpu.png`. In this run the probe
could not produce a renderer because this host has no usable Vulkan physical
device, so the image is a phosh proof and is not a GPU-rendered phoc frame.

## Renderer attempts and errors

wlroots 0.18 refuses both requested renderers before EGL/Vulkan device creation
when its Wayland backend has no DRM fd:

- `WLR_RENDERER=gles2`: `Cannot create GLES2 renderer: no DRM FD available`
- `WLR_RENDERER=vulkan`: `Cannot create Vulkan renderer: no DRM FD available`

The fallback Zink EGL probe reaches the LodOS ICD after using the guest-safe ICD
JSON, but device enumeration fails with `VK_ERROR_INITIALIZATION_FAILED` and
`ZINK: failed to choose pdev`. Host `vulkaninfo --summary` reports that it
`Failed to detect any valid GPUs in the current config`; `/dev/dri` is absent.
There is no hardware renderer or honest FPS estimate available in this host
environment. Re-run the script on the Intel GPU host to collect the renderer
line and test the Zink probe.
# T073 runner status

The no-render-node desktop compositor cannot create wlroots' GLES2 or Vulkan
renderer: wlroots 0.18's Wayland output reports `Basic output test failed for
WL-1` when running the phoc session against lodos-wl. The T073 capture therefore
uses the established pixman phoc path and captures the phosh session with its
visible Foot demo so the PNG contains substantial desktop content. Separately, the EGL probe uses the same
guest Mesa Zink and LodOS ICD environment and reports its actual `GL_RENDERER`
on the runner's Intel Arc. This verifies GPU-backed Zink initialization, but
does not establish that phoc itself is GPU-rendered. The next required step for
that is a no-DRM wlroots renderer/output fix (or a GLES-capable nested backend).
