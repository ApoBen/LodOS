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

## T089 investigation (wlroots 0.18.2-3)

The installed PC guest package is `libwlroots-0.18` version `0.18.2-3`; the
matching upstream tag resolves to commit
`cda69b696d65a53d5d5e75dfed059a3803e0d700`. In `render/wlr_renderer.c`,
`renderer_autocreate()` calls `open_preferred_drm_fd()` and refuses GLES2 if
there is no fd. The GLES2 EGL constructor is only
`wlr_egl_create_with_drm_fd()`, which selects EGL device/GBM platforms from that
fd. A surfaceless constructor can address this first gate, but does not make
the no-DMA-BUF output path work.

The Wayland backend only advertises `WLR_BUFFER_CAP_SHM` for lodos-wl, while
`render/gles2/renderer.c` initializes the renderer with
`WLR_BUFFER_CAP_DMABUF` only. Its output render-target creation imports a
DMA-BUF as an EGL image. With no common render-buffer capability, renderer /
allocator selection cannot produce an output buffer accepted by the nested
Wayland backend. Completing the task therefore also needs GLES rendering into
an intermediate target plus pixel readback/conversion into a shm buffer (or a
new shm-backed GLES render target), including correct synchronization and
damage handling. Merely skipping the no-DRM check would still fail the Wayland
output test and would not produce a GPU-rendered frame.

This runner has no `/dev/dri` device, so even a complete implementation cannot
be validated against a working Zink -> LodOS ICD -> GPU path here. No T089
wlroots patch or GPU screenshot was produced; claiming a renderer or frame
would be unsupported. Revisit on the GPU-enabled runner with implementation
and runtime validation of both no-DRM EGL creation and shm output readback.

## T089 attempt 3 recheck

The current runner still has no `/dev/dri` (the path does not exist), so the
LodOS ICD cannot enumerate a usable host Vulkan physical device and Zink cannot
render. The wlroots source and PC guest rootfs are present, but this missing
host device prevents end-to-end validation of the required Zink renderer and
non-black phoc frame. The acceptance script expects `scripts/pc-phoc-gles.sh`,
which is intentionally not supplied: a script that reports a fabricated GLES
renderer or substitutes pixman would violate T089's output requirement and D22.
Resume on a GPU-enabled runner; implement and validate wlroots no-DRM EGL
creation and SHM readback there before adding the capture script.

## T089 attempt 4 recheck

The acceptance entrypoint now exists and refuses to claim a renderer when the
required runtime is unavailable. This runner still has no `/dev/dri`, so the
LodOS Vulkan ICD has no host physical device for Zink. Independently, the
wlroots 0.18 Wayland backend only accepts SHM buffers while its GLES2 output
path requires DMA-BUF; no GLES render-target-to-SHM readback implementation is
present. A renderer line or screenshot cannot be produced honestly here. The
script reports this blocker and exits nonzero; complete the wlroots render and
readback implementation, then validate on a GPU-enabled host.

## T089 attempt 5 implementation boundary

The pinned source is present at `build/wlroots-src` (wlroots 0.18.2,
`cda69b696d65a53d5d5e75dfed059a3803e0d700`). The GLES renderer initializes
`render_buffer_caps` as DMA-BUF only and its output path imports render buffers
through `wlr_buffer_get_dmabuf()`. Although the renderer can import CPU pixel
buffers as textures, that is the input-texture path; it does not provide an
SHM render target or readback to the Wayland backend's SHM output buffers.
`backend/wayland/output.c` advertises SHM formats when the nested compositor
has no linux-dmabuf protocol. Therefore bypassing the renderer's DRM-FD gate
alone cannot produce a frame: a correct change needs render-target allocation,
GLES framebuffer rendering, GPU completion/readback, pixel-format conversion,
and SHM output-buffer lifecycle/damage handling.

The runner has no `/dev/dri` device (`ls /dev/dri` reports that it does not
exist), so its LodOS ICD cannot expose a physical GPU to Zink. This prevents
runtime validation of both a new surfaceless EGL constructor and the required
readback/output path. No patch or screenshot is claimed. The existing
`scripts/pc-phoc-gles.sh` remains a fail-closed blocker entrypoint, not an
implementation. Resume on a GPU-enabled runner and implement/test the EGL and
SHM output paths before reporting `PHOC_RENDERER`.

## T091 runtime entrypoint

`scripts/pc-phoc-gles.sh` now installs the T090-built wlroots library into the
PC guest's private `/opt/lodos-wlr/lib`, starts `lodos-wl` and `vkb_server`,
and launches nested phoc with `LODOS_WLR_NODRM=1`, `WLR_RENDERER=gles2`, and
Mesa Zink. It extracts the `GL renderer:` line from phoc's wlroots log,
captures the nested output through the lodos-wl control socket, and shuts down
its guest and host processes on exit. It exports the host runtime directory
that `pc-guest.sh` binds into the guest, so phoc can connect to the nested
Wayland socket. This checkout's current environment still
has no `/dev/dri`, so an Arc-backed runtime result and
`docs/screens/T089-phoc-gles.png` must come from the GPU runner's acceptance
execution; no renderer or screenshot is claimed here.

The prior GPU-runner attempt failed before renderer initialization because
Debian phoc looks up `wlr_output_is_drm` even with the DRM backend disabled.
The launcher builds a no-DRM compatibility shim for this predicate and the
panel-orientation helper, and preloads it into the phoc process only. The
wlroots patch also exports the panel-orientation helper for rebuilt libraries.
Runtime verification remains pending.

The runner's next attempt reported another phoc load-time undefined symbol,
`wlr_xwayland_set_cursor`. The packaged phoc binary retains this reference
although the T091 headless config disables Xwayland. The launcher now adds a
phoc-only no-op ABI shim for that cursor setter, matching the existing
compatibility treatment for DRM-only helpers. Runtime verification remains
pending on the GPU runner.
