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

Review of the T146 histogram shows no `vkUpdateDescriptorSets` calls, despite descriptor sets being allocated and push descriptor updates occurring. This places the current investigation on descriptor writes, rather than texture image upload. The ICD's descriptor update template emulation is local, and applications may request the KHR proc spelling. Added explicit KHR aliases for create, destroy, and update-template calls. If the update call was dropped because zink requested the KHR spelling, the host would retain null image/sampler descriptors and sample black while `solid_shader` remains red. This cause is a code-based hypothesis pending Arc trace after the change.

Added `VKB_ICD_TRACE=1` diagnostics for template creation, update calls, registry hits/misses, and expanded write counts. Added a CPU unit regression covering registration and retention of a `VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER` entry. `bash native/vk-bridge/test/desc_template_test.sh` passes. Arc acceptance output after this fix is pending runner execution; no post-fix BATCH/NOBATCH result is claimed here.

Correction after code generation inspection: the generated device proc table already maps the core and KHR descriptor-update-template names to the same ICD wrappers, so the explicit KHR alias entries are not evidence of the root cause. T146 also records `vkCmdPushDescriptorSet` calls; absence of ordinary `vkUpdateDescriptorSets` alone cannot explain the sampled zeros. Added ICD trace output for push-descriptor write type/count/binding and the first image-info handles so an Arc trace can show whether zink submits texture descriptors and what the bridge receives. The actual descriptor path fault remains unproven until that trace is captured.

## T150 push trace

Goal: prove whether push-descriptor image/sampler handles survive guest->host.

- ICD (guest, `VKB_ICD_TRACE=1`): `push_write i= type= count= binding=` and `push_image sampler= view= layout=` for each `vkCmdPushDescriptorSet(KHR)` write, printed to stderr. Values are the guest-side handle IDs as sent on the wire.
- Server (host, `VKB_TRACE=<file>`): one `PUSHW` line per write, printed from generated `srv_vkCmdPushDescriptorSet[KHR]` right before the real driver call (`vkr_srv_trace_push`, `server/vkb_server.c`). Covers both the batched (`VKB_CMD_STREAM`) and unbatched paths, since both go through `vkr_srv_dispatch`. Handles are host handles after `vkr_h_in`; `sampler=0x0` means unset or no image info.
- Fields: `i`=write index, `type`=VkDescriptorType, `count`=descriptorCount, `binding`=dstBinding, `sampler`/`view`=pImageInfo[0] host handles, `layout`=pImageInfo[0].imageLayout (VkImageLayout enum, decimal), `layout_obj`=host VkPipelineLayout.
- Nested-handle check: `vkrr_VkDescriptorImageInfo` already unwraps sampler and imageView via `vkr_h_in` in the generated decoder (`gen/rpcgen.py`), so no fix was needed. Confirmed by reading the generated code; runtime not yet verified on Arc.
- Compare ICD `push_image sampler=N view=M` with server `PUSHW ... sampler=0x.. view=0x..` for the same write. ICD values are wire IDs and server values are host handles, so they should not be equal; a zero or missing server handle where the ICD had a nonzero ID is the failure signature.
- Run: `scripts/pc-glesprobe-guest.sh` with `VKB_TRACE=<file> VKB_ICD_TRACE=1` (needs the Arc host GPU).

### T150 a2: findings from the a1 Arc run and the fix
- a1 Arc run (`orch/logs/T150.accept.log`): server `PUSHW` shows only `type=6` (UNIFORM_BUFFER), bindings 0-4, from template 65536 (`templates[0]`, UBO-only push set). No image push write ever reached the server.
- `UpdateDescriptorSetWithTemplate` was called with handles 80/58/92/114/103, which the ICD never issued (template ids start at 65536). Template 65537 was created but never used.
- Root cause: the spec signature is `vkUpdateDescriptorSetWithTemplate(device, descriptorSet, template, pData)`. `icd/icd.c` declared `(device, template, set, pData)`, so the set handle was looked up as a template, missed, and every texture update was dropped. zink calls the spec order (`zink_descriptors.c`: `UpdateDescriptorSetWithTemplate(dev, desc_sets[type], templates[type+1], ...)`). This explains "textures sample 0" more directly than push-descriptor handle loss.
- Fix: parameter order corrected in `icd_vkUpdateDescriptorSetWithTemplate`; the trace now prints `set=`. Regression check in `test/desc_template_test.c` drives the spec order and requires a registry hit. Passing the old order no longer compiles (pointer-type mismatch).
- Trace additions: `expanded_template` now prints `push_write`/`push_image` (cmdbuf path, template push) and `update_write`/`update_image` (descriptor-set path, where zink's texture writes go).
- Note: zink does not push texture descriptors (the push set is UBO-only), so `push_image` will not appear for texture writes. Texture evidence is in `update_image`. The accept's `push_image` grep cannot match the zink texture path as written.

## T142 fix

Root cause: `icd_vkUpdateDescriptorSetWithTemplate` in `native/vk-bridge/icd/icd.c` took `(device, template, set, pData)`. The Vulkan spec order is `(device, set, template, pData)`. zink passes the spec order, so the bridge looked the descriptor set handle up as a template (miss), and every texture descriptor update was silently dropped. The sampler therefore read a null descriptor and returned `0,0,0,0`. `rgbx_shader` and `solid_shader` do not sample a texture, so they stayed correct. This is the T139 symptom. Evidence: T150 a1 Arc log (`orch/logs/T150.accept.log`) showed `UpdateDescriptorSetWithTemplate` set IDs 80/58/92/114/103 with template 65537, never issued by the ICD.

Fix: parameter order corrected to spec order (commit `d639e2f`, T150 a2). `VKB_ICD_TRACE=1` prints `set=` and `find_template ... hit/miss`. The earlier KHR-alias hypothesis (above) is superseded: the generated proc table already mapped both spellings to the same wrapper. Upload path, push descriptors, and sampler handles were not the fault. Regression: `native/vk-bridge/test/desc_template_test.c` drives `(device, set, template, pData)` and requires a registry hit for the template; `bash native/vk-bridge/test/desc_template_test.sh` passes. Passing the old order no longer compiles.

Post-fix results (no `/dev/dri` in the author sandbox, so these come from the T150 accept run on Turnip, not Arc):

```text
BATCH CASE rgba_linear center=255,0,0,255 glerr=0x0000
BATCH CASE rgba_mipdefault center=0,0,0,255 glerr=0x0000
BATCH CASE bgra_linear center=255,0,0,255 glerr=0x0000
BATCH CASE bgra_rowlength center=255,0,0,255 glerr=0x0000
BATCH CASE bgra_subimage center=255,0,0,255 glerr=0x0000
BATCH CASE rgbx_shader center=255,0,0,255 glerr=0x0000
BATCH CASE solid_shader center=255,0,0,255 glerr=0x0000
NOBATCH CASE rgba_linear center=255,0,0,255 glerr=0x0000
NOBATCH CASE rgba_mipdefault center=0,0,0,255 glerr=0x0000
NOBATCH CASE bgra_linear center=255,0,0,255 glerr=0x0000
NOBATCH CASE bgra_rowlength center=255,0,0,255 glerr=0x0000
NOBATCH CASE bgra_subimage center=255,0,0,255 glerr=0x0000
NOBATCH CASE rgbx_shader center=255,0,0,255 glerr=0x0000
NOBATCH CASE solid_shader center=255,0,0,255 glerr=0x0000
```

Pre-fix Arc (`orch/logs/T142.accept.log`, 14:48): all textured cases `0,0,0,0`, `rgbx_shader` `0,0,0,255`, `solid_shader` red.

Open blocker for `orch/accept/T142.sh`: the accept requires `bgra_linear` to be blue. The probe fills those bytes as `(0,0,255,255)` and uploads them as `GL_BGRA_EXT`/`GL_UNSIGNED_BYTE`. Byte 0 is B, so the correct sample is red (`255,0,0`), which both Turnip and the fixed bridge produce. The accept's blue check cannot pass on a correct driver. Probe pixel values and the accept script must not be edited per task rules, so this needs a decision from the owner. Arc post-fix accept output is still pending.

### T142 a11: Arc post-fix run (commit d639e2f)

`orch/accept/T142.sh` on Arc A750 (zink, Vulkan 1.3), both modes: `solid_shader`, `rgba_linear`, `rgbx_shader`, `bgra_*` all `center=255,0,0,255`, `glerr=0x0000`. Textured cases now sample real data (pre-fix: `0,0,0,0`). The script still fails at `BATCH bgra_linear not blue`. The probe bytes are `(0,0,255,255)` in `GL_BGRA_EXT`, which is R=255, so red is the correct output. Accept not passable without editing the probe or accept (forbidden). Owner decision needed on the `bgra_linear` expectation.
