# T097 zink GLES2 texture-format probe

Probe: `tools/glesprobe/glesprobe`, surfaceless EGL, GLES2, 64x64 RGBA texture FBO. The requested zink run was not available in this environment: setting `MESA_LOADER_DRIVER_OVERRIDE=zink` still selected llvmpipe. Local output:

```text
RENDERER llvmpipe (LLVM 23.1.4, 256 bits)
EXT 1 1
CASE rgba_linear center=255,0,0,255 glerr=0x0000
CASE rgba_mipdefault center=0,0,0,255 glerr=0x0000
CASE bgra_linear center=255,0,0,255 glerr=0x0000
CASE bgra_rowlength center=255,0,0,255 glerr=0x0000
CASE bgra_subimage center=255,0,0,255 glerr=0x0000
CASE rgbx_shader center=255,0,0,255 glerr=0x0000
```

The BGRA upload, row-length, subimage, and RGBX shader cases work on llvmpipe; only the deliberately mip-incomplete default-filter control is black. This does not establish zink behavior; the acceptance run on Arc must supply that evidence.

Arc runner result from T136 (`orch/logs/T136.accept.log`):

```text
RENDERER zink Vulkan 1.4(Intel(R) Arc(tm) A750 Graphics (DG2) (INTEL_OPEN_SOURCE_MESA))
EXT 1 1
CASE rgba_linear center=255,0,0,255 glerr=0x0000
CASE rgba_mipdefault center=0,0,0,255 glerr=0x0000
CASE bgra_linear center=255,0,0,255 glerr=0x0000
CASE bgra_rowlength center=255,0,0,255 glerr=0x0000
CASE bgra_subimage center=255,0,0,255 glerr=0x0000
CASE rgbx_shader center=255,0,0,255 glerr=0x0000
PASS
```

Conclusion: Zink correctly samples all tested wlroots-style upload formats. This points to wlroots GL state/draw sequencing, not BGRA upload. The no-DRM draw path now reapplies linear min/mag filters after the requested filter mode, ensuring that override is the effective sampling state. The Arc T089 run must confirm whether this fixes the draw.

## Via bridge (T139)

Raw probe output from the guest Zink client through libvulkan_lodos.so and the host Arc ICD:

```text
BATCH CASE rgba_linear center=0,0,0,0 glerr=0x0000
BATCH CASE rgba_mipdefault center=0,0,0,0 glerr=0x0000
BATCH CASE bgra_linear center=0,0,0,0 glerr=0x0000
BATCH CASE bgra_rowlength center=0,0,0,0 glerr=0x0000
BATCH CASE bgra_subimage center=0,0,0,0 glerr=0x0000
BATCH CASE rgbx_shader center=0,0,0,255 glerr=0x0000
NOBATCH CASE rgba_linear center=0,0,0,0 glerr=0x0000
NOBATCH CASE rgba_mipdefault center=0,0,0,0 glerr=0x0000
NOBATCH CASE bgra_linear center=0,0,0,0 glerr=0x0000
NOBATCH CASE bgra_rowlength center=0,0,0,0 glerr=0x0000
NOBATCH CASE bgra_subimage center=0,0,0,0 glerr=0x0000
NOBATCH CASE rgbx_shader center=0,0,0,255 glerr=0x0000
```

Verdict: all sampled texture draws are black in both bridge modes, while BATCH and NOBATCH match. This proves that the end-to-end bridged GLES rendering path differs from native Zink; it does not isolate the fault specifically to upload handling. The probe logs only the final sampled color, not staging-buffer contents, Vulkan image contents, or command execution results. Inspect those stages before attributing the failure to the ICD or changing it.

The probe now also emits `CASE solid_shader` from a fragment shader that returns opaque red without sampling a texture. On a rerun, red from this case with black sampled-texture cases isolates the failure to texture upload/sampling; black from both points to shader/draw execution through the bridge. This case is not yet measured on Arc.

## T146 trace

Run `VKB_TRACE=build/T146-vkb-trace.log bash scripts/pc-glesprobe-guest.sh` on the Arc runner. The server appends one Vulkan command name per dispatch and enabled device extension names (`EXT ...`) to the trace. The acceptance run saves its captured trace at `orch/logs/T146.accept.log`.

results: see orch/logs/T146.accept.log

## T142 fix

T146's Arc trace narrows the failing path: it enables no `VK_EXT_host_image_copy`, and it records eight `vkCmdCopyBufferToImage` calls for the probe. The associated BATCH and NOBATCH results show `solid_shader` red, while every sampled texture remains zero. This confirms shader/draw/readback work and places the fault on the sampled-image upload path. It rules out (a), but does not by itself separate staging-memory contents/synchronization from copy-region or image data handling.

The expected `SRCSUM` diagnostics are absent from both `orch/logs/T146.accept.log` and `build/T146-vkb-trace.log`; the trace records command names and `vkMapMemory`, but not mapped source bytes or copy regions. The generated `vkCmdCopyBufferToImage` codec does serialize `regionCount` and every `VkBufferImageCopy` member, so there is no static evidence of a missing region field. The server also copies mapped shadow memory to the host mapping before both `vkQueueSubmit` and `vkQueueSubmit2`. These checks do not prove the runtime source bytes or region values are correct. Therefore the available Arc evidence does not establish a bridge root cause, and no code fix can be justified from it. `VK_EXT_host_image_copy` is already absent from the advertised extension list. The guest probe already includes `solid_shader`, and T142 acceptance checks it in both modes. No post-fix BATCH/NOBATCH measurements are available; the Arc output above remains the failing baseline.
