# DXVK 2.7.1 / vkd3d-proton 3.1 vs Mali-G720 (Mali blob, T206)

Tool: `tools/vk-gap.py docs/research/mali-g720-vk.json data/vk-requirements/dxvk-2.7.1.json data/vk-requirements/vkd3d-proton-3.1.json`
Requirements (upstream source, pinned):
- `data/vk-requirements/dxvk-2.7.1.json`: doitsujin/dxvk@v2.7.1 (c3dd74be). `dxvk_device_info.cpp` ENABLE_* table, rows with require=true (L685-900; fatal in `checkDeviceCompatibility`, L639-644). API 1.3 from `dxvk_instance.h:12`.
- `data/vk-requirements/vkd3d-proton-3.1.json`: HansKristian-Work/vkd3d-proton@v3.1 (4522cc1a). No static required-ext table in v3.1; required items derived from hard-fail checks in `libs/vkd3d/device.c` (E_INVALIDARG at L2499-2671). API 1.3 from `include/vkd3d.h:53`.

Input: Mali blob dump (POCO X7 Pro, Mali-G720 MC7, API 1.3.278, driver v1.r49p1). Feature data covers core 1.0-1.3 only, so ext-gated feature structs are not in the dump.

## VERDICT
- dxvk-2.7.1: **init=no** missing=9 unknown=1
- vkd3d-proton-3.1: **init=no** missing=7 unknown=2

## Missing items

| item | needed by | Mali | kind | emulable? (assessment) |
|---|---|---|---|---|
| VK_EXT_robustness2 (ext) | DXVK, vkd3d | absent (Mali has VK_EXT_image_robustness only) | ext | No direct equivalent. Needs DXVK/vkd3d fork or bridge-side patch. |
| robustBufferAccess2 | DXVK, vkd3d | ext absent | feat | Partial: robustBufferAccess (present) gives weaker OOB guarantees. Patch DXVK to drop the require flag. Perf and correctness risk. |
| nullDescriptor | DXVK, vkd3d | ext absent | feat | Yes: bind dummy descriptors for unbound slots in the bridge. Needs DXVK patch. |
| robustImageAccess2 | vkd3d | ext absent | feat | Partial, same as robustBufferAccess2. |
| VK_KHR_pipeline_library (ext) | DXVK (require=true) | absent | ext | Only needed for GPL. Mali has no VK_EXT_graphics_pipeline_library either, so DXVK can run without GPL. Patch: drop require flag. |
| textureCompressionBC | DXVK (true) | false; all BCn formats 0x0 | feat | Yes: transcode BC1-7 to ASTC LDR (Mali exposes ASTC) at upload. Costs CPU/GPU time and quality. Largest gap for game textures. |
| shaderClipDistance / shaderCullDistance | DXVK (true) | false | feat | Yes: SPIR-V lowering (clip via discard or extra varyings). Shader-side work. |
| multiViewport | DXVK (true) | false; maxViewports 1 | feat | Partial: viewport index lowering or multi-pass. Patch needed. |
| fillModeNonSolid | DXVK (true) | false | feat | Partial: wireframe via line expansion. Rarely used by games. |
| VK_EXT_vertex_attribute_divisor (ext) | vkd3d (hard) | absent; Mali exposes VK_KHR_vertex_attribute_divisor (spec 1) | ext | Yes: name alias. The KHR struct is a typedef of the core struct (vulkan_core.h:13896). vkd3d patch: accept the KHR name. |
| vertexAttributeInstanceRateDivisor / ZeroDivisor | vkd3d (hard) | ext name mismatch | feat | Yes, once the alias is accepted. |

## Unknown (not in dump; re-check with full dump)
- DXVK: maintenance5 (ext VK_KHR_maintenance5 is present, so likely OK).
- vkd3d: maintenance5, maintenance6 (both exts present; features unverified).

## Not checked by the tool (properties, not in dump)
- vkd3d: transformFeedbackQueries (device.c L2502); single-texel alignment (L2512-2520).

## Follow-ups
- Capture a PanVK JSON on the phone (`tools/vkprobe`, no device writes). Expect a different ext set. Run the tool on it.
- Extend the dump to ext feature structs (maintenance5/6, robustness2, divisor). Current dump only covers core features.
- Patch plan (if chosen): DXVK patch relaxing require flags for robustness2 / pipeline_library; BCn transcode layer; vkd3d alias for vertex divisor. Track under patches/ per GEMINI.md rules.

## Notes
- Verdict is `init=no` for both. Missing items are listed above; `init=yes` would need all of them emulated or patched.
- Accept script expects >=5 required exts for DXVK. Source-faithful count is 4 (VK_EXT_robustness2, VK_KHR_maintenance5, VK_KHR_pipeline_library, VK_KHR_swapchain). The list was not padded.
