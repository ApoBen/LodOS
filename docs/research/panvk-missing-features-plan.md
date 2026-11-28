# Implementation Plan: Closing Missing PanVK Features for DXVK and vkd3d-proton on Mali-G720 (T227)

## Summary

`docs/research/panvk-dxvk-gap.md` established that upstream Mesa `main` PanVK (`PAN_ARCH == 12`, Mali-G720 MC7) closes all extension and Vulkan 1.4 gaps seen on the proprietary ARM Mali blob, leaving only two classes of blockers:

1. **DXVK 2.7.1 blockers** (`missing=6`): hardware-absent `textureCompressionBC` (requires compute/layer decode outside this plan) plus five core/shader capabilities: `fillModeNonSolid`, `multiViewport` (paired with `shaderOutputViewportIndex`), `shaderClipDistance`, `shaderCullDistance`, and `geometryShader` (already implemented experimentally behind `drirc.misc.enable_gs_xfb`).
2. **vkd3d-proton 3.1 blockers** (`missing=2`): `VK_EXT_transform_feedback` (plus `transformFeedbackQueries`) and `robustImageAccess2`.

Auditing upstream Mesa `main` sources and active FreeDesktop GitLab Merge Requests shows that **four of these seven features already have active upstream implementations or near-complete MRs** (`!44118` + `!46383` for `geometryShader`, `!40343` for `shaderClipDistance`, `!43156` for `shaderCullDistance`, `!43359` for `VK_EXT_transform_feedback`). The remaining three (`robustImageAccess2`, `fillModeNonSolid`, `multiViewport`) lack Mali v12 native fixed-function hardware support to varying degrees and require targeted NIR lowering, `src/poly/` geometry expansion, or multi-viewport decomposition.

| Feature | Required by | Difficulty | Primary Mechanism in Mesa | Upstream Status (`gitlab.freedesktop.org`) |
| :--- | :--- | :--- | :--- | :--- |
| `geometryShader` | DXVK | **S** (enable/stabilize) | `src/poly/` SW VS + compute GS (`enable_gs_xfb`) | Partially merged ([!44118](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/44118)); fixes in [!46383](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/46383), [!38401](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/38401) |
| `robustImageAccess2` | vkd3d-proton | **M** | `nir_lower_robust_access` + format-aware OOB `(0,0,0,1)` / `(0,0,0,0)` & `tg4` LOD check | Missing in PanVK; proven pattern in v3dv [!39430](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/39430) & Honeykrisp |
| `shaderClipDistance` | DXVK | **M** | Varying offset 0 + linked FS prolog `discard` (`pan_nir_build_fs_prolog`) | Open MR [!40343](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/40343) |
| `shaderCullDistance` | DXVK | **S** (after `!40343`) | Shared 8-distance clip/cull budget + prolog/epilog wiring on v10+ | Open MR [!43156](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/43156) |
| `VK_EXT_transform_feedback` | vkd3d-proton | **L** | `nir_lower_xfb_to_stores` compute VS variant (`PANVK_VS_VARIANT_XFB`) + `libpan_xfb_scatter_copy` | Open MR [!43359](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/43359) (reported CTS-clean) |
| `fillModeNonSolid` | DXVK | **M–L** | Poly/compute triangle-to-line/point expansion (no native Mali HW polygon mode) | Not started in PanVK; needed via `src/poly/` expansion |
| `multiViewport` | DXVK | **L** | Per-viewport draw iteration or SW primitive binning + `VIEWPORT`/`SCISSOR` array | Not started; single `VIEWPORT` register in v12 (`!43960` added `shaderOutputLayer`) |

---

## Per-feature analysis

### fillModeNonSolid

- **Difficulty:** **M–L**
- **Hardware & Panfrost GL reality:** Mali Valhall/5th-gen (`src/panfrost/genxml/v12.xml`) exposes draw modes (`Points`, `Lines`, `Triangles`, etc.) in `Primitive Flags`, but **lacks a hardware triangle-rasterizer polygon fill override** equivalent to `VK_POLYGON_MODE_LINE` / `VK_POLYGON_MODE_POINT` (unlike Apple AGX in `hk_cmd_draw.c#L2427`, which programs `cfg.polygon_mode` directly). Upstream sets `.fillModeNonSolid = false` at [`panvk_vX_physical_device.c#L325`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L325). Panfrost Gallium (`pan_screen.c`) similarly relies on CPU/primconvert fallback rather than a Valhall hardware polygon-mode bit; generic [`nir_lower_poly_line_smooth.c`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/compiler/nir/nir_lower_poly_line_smooth.c) only handles alpha coverage for smooth AA lines/polys, not wireframe rasterization. Broadcom `v3dv` advertises `.fillModeNonSolid = true` ([`v3dv_device.c#L343`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/broadcom/vulkan/v3dv_device.c#L343)) on V3D rasterizer states, whereas Turnip (`tu_device.cc#L469`) and NVK (`nvk_physical_device.c#L370`) use native GPU polygon mode bits.
- **Approach:** Reuse PanVK's existing `src/poly/` (`libpoly` / `libpan/geometry.cl`) compute geometry expansion pipeline (`csf/panvk_vX_cmd_draw.c#L772`). When dynamic/static `polygon_mode` is `LINE` or `POINT` on triangle primitives (and not emulated by a full GS), run SW VS -> `libpoly` draw-mode conversion (`triangle -> 3 lines (6 indices)` or `3 points`), emitting hardware `Lines`/`Points` indirect draw parameters into a `tiler`-ready buffer. Note that for `VK_POLYGON_MODE_LINE`, edge flags only matter for quads/polygons if GS/unrolling decomposes them; standard triangles emit all 3 edges.
- **Files to touch:**
  - `src/panfrost/vulkan/panvk_vX_physical_device.c` (`fillModeNonSolid`)
  - `src/panfrost/vulkan/csf/panvk_vX_cmd_draw.c` (route `VK_POLYGON_MODE_LINE`/`POINT` through `prepare_poly`)
  - `src/panfrost/libpan/geometry.cl` / `src/poly/prim.h` (triangle-to-edge/vertex index expansion kernel)
- **Performance cost:** Zero overhead for normal `VK_POLYGON_MODE_FILL` draws. Non-solid draws incur SW VS + compute index-generation pass + indirect draw overhead (acceptable since games rarely render main scenes in wireframe, and DXVK primarily needs the feature bit to initialize).
- **Dependencies:** Depends on stabilized `src/poly/` indirect compute path (`geometryShader` infrastructure).
- **Upstream status:** No open PanVK MR; [`!38897`](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/38897) reduced Zink warnings, while DXVK 2.7.1 still hard-requires `fillModeNonSolid`.

### multiViewport (+ shaderOutputViewportIndex)

- **Difficulty:** **L**
- **Hardware & Panfrost GL reality:** Mali v12 `VIEWPORT` descriptor ([`v12.xml#L1971-L1978`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/genxml/v12.xml#L1971-L1978)) holds a single `{Min/Max X, Min/Max Y, Min/Max Depth}` bounding box, and CSF draw setup writes one `VIEWPORT_HIGH`/`VIEWPORT_LOW` and `SCISSOR_BOX` register pair per IDVS job ([`csf/panvk_vX_cmd_draw.c#L1158-L1235`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/csf/panvk_vX_cmd_draw.c#L1158-L1235)). Note that `Primitive Flags` in `v12.xml#L1359` defines a `Scissor array enable` bit (referenced in `csf/panvk_vX_cmd_draw.c#L1166`: `/* XXX: Switch scissor_array_enable to true and use array based variant */`), which supports an array of scissor boxes, whereas **viewport coordinate transformation itself is lowered in NIR** via `nir_lower_viewport_transform` (`pan_screen.c#L882`: `caps->viewport_transform_lowered = true`; [`nir_lower_viewport_transform.c`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/compiler/nir/nir_lower_viewport_transform.c#L78-L109)) using `load_viewport_scale` and `load_viewport_offset` sysvals (`panvk_vX_shader.c#L83-L88`). Upstream sets `multiViewport = false`, `shaderOutputViewportIndex = false`, and `maxViewports = 1` ([`panvk_vX_physical_device.c#L330,L437,L1004`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L1004)). By contrast, Apple AGX (`hk_cmd_draw.c#L2048-L2158`), Qualcomm Turnip (`tu_device.cc#L474`), and NVIDIA NVK (`nvk_physical_device.c#L375`) push hardware viewport arrays natively; Raspberry Pi `v3dv` keeps `.multiViewport = false` (`v3dv_device.c#L348`).
- **Approach:** Two-part implementation mirroring merged MR [`!43960`](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/43960) (`shaderOutputLayer`):
  1. **Viewport transform & scissor arrays:** Store up to `16` (`PANVK_MAX_VIEWPORTS`) viewport scales/offsets in command-buffer sysvals (`viewport_scales[16]`, `viewport_offsets[16]`) and enable `cfg.scissor_array_enable = true` in `Primitive Flags` with an uploaded scissor descriptor array.
  2. **Shader & primitive routing:** Update `nir_lower_viewport_transform` (or a PanVK pre-pass) to index `scale[viewport_idx]` and `offset[viewport_idx]` using `VARYING_SLOT_VIEWPORT` (clamped to `0` when unwritten in VS/GS, matching `hk_shader.c#L743`), and wire `shaderOutputViewportIndex` in the CSF hardware draw/GS `poly` path (`IDVS` accepts per-primitive viewport/scissor index if scissor array + lowered viewport coords match, or falls back to multi-draw bucketed by `viewport_index` via `poly` compute culling when scissor/depth-range differ across viewports).
- **Files to touch:**
  - `src/panfrost/vulkan/panvk_vX_physical_device.c` (`multiViewport`, `shaderOutputViewportIndex`, `maxViewports = 16`)
  - `src/panfrost/vulkan/csf/panvk_vX_cmd_draw.c` (`prepare_vp`, `scissor_array_enable`, sysval viewport table)
  - `src/panfrost/vulkan/panvk_vX_shader.c` and `src/compiler/nir/nir_lower_viewport_transform.c`
  - `src/panfrost/compiler/` (pass viewport/scissor index out of VS/GS)
- **Performance cost:** Negligible when `viewportCount == 1` (`viewport_index == 0` constant-folds); multi-viewport GS draws incur indirect UBO/sysval indexing (and draw splitting only if depth bounds differ per viewport).
- **Dependencies:** Scissor array descriptor bring-up in `csf/panvk_vX_cmd_draw.c`; full CTS verification of `shaderOutputViewportIndex` requires `multiViewport = true` (`!43960` noted CTS gates `shaderOutputLayer` similarly).
- **Upstream status:** Open/missing (`!43960` merged `shaderOutputLayer` on CSF, setting up the `IDVS` / subqueue state pattern).

### shaderClipDistance

- **Difficulty:** **M**
- **Hardware & Panfrost GL reality:** Mali Valhall/5th-gen hardware has **no hardware clip-plane / clip-distance unit** (`src/gallium/drivers/panfrost/pan_screen.c#L878` sets `caps->clip_planes = 0`, and `panvk_vX_physical_device.c#L354` sets `shaderClipDistance = false`, `maxClipDistances = 0`). Generic Mesa [`nir_lower_clip.c`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/compiler/nir/nir_lower_clip.c) provides `nir_lower_clip_fs` (inserting `discard_if` in fragment shaders based on interpolated `VARYING_SLOT_CLIP_DIST0/1`) and `nir_lower_clip_vs`, while [`nir_lower_clip_disable.c`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/compiler/nir/nir_lower_clip_disable.c) strips disabled planes.
- **Approach:** Upstream **MR `!40343`** (`panvk: Implement shaderClipDistance`) solves the Vulkan dynamic/independent shader problem cleanly on v9/v10+:
  1. Reserve fixed varying offsets (`fixed_varying_mask`) so VS-written `VARYING_SLOT_CLIP_DIST0` always packs at offset `0` in the varying buffer and record `info->vs.clip_distance_array_size`.
  2. In `csf/panvk_vX_cmd_draw.c` (`link_fs_prolog`), when `vs->info.vs.clip_distance_array_size > 0`, compile/cache a small linked **FS prolog** (`pan_nir_build_fs_prolog` in `pan_nir_prolog.c`, cached in `panvk_linked_shader_cache.c`) that interpolates up to 8 clip-distance varyings via `LD_VAR_BUF` and emits `discard` if any distance `< 0` (`ATEST`/helper-invocation flow adjustments in `va_insert_flow.c` and `bi_helper_invocations.c`).
- **Files to touch:**
  - `src/panfrost/vulkan/panvk_vX_physical_device.c`, `panvk_vX_shader.c`, `csf/panvk_vX_cmd_draw.c`, `panvk_linked_shader_cache.{c,h}`
  - `src/panfrost/compiler/pan_nir_prolog.{c,h}`, `pan_nir_lower_noperspective.c`, `bifrost/valhall/va_pack.c`, `bifrost/bi_ra.c`
- **Performance cost:** Zero cost when a VS does not write `gl_ClipDistance`. When active, an extra FS prolog runs before the main FS (`<= 8` varying loads + branch/ATEST discard); avoids costly CPU/compute primitive clipping except near degenerate `W <= 0` triangles.
- **Dependencies:** Requires Mali Valhall+ linked FS prolog / `panvk_linked_shader_cache` (included in `!40343`).
- **Upstream status:** Active open **MR [`!40343`](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/40343)** by Collabora/Igalia.

### shaderCullDistance

- **Difficulty:** **S** (built directly on top of `!40343`)
- **Hardware & Panfrost GL reality:** Mali lacks native hardware cull distances (`panvk_vX_physical_device.c#L355,L1043`: `shaderCullDistance = false`, `maxCullDistances = 0`). Like `v3dv` (`shaderClipDistance = true, shaderCullDistance = false` at `v3dv_device.c#L375-376`), Vulkan allows independent support, and clip + cull share a combined maximum of `8` distances (`maxCombinedClipAndCullDistances = 8`).
- **Approach:** Upstream **MR `!43156`** (`panvk: Advertise shaderCullDistance support`) extends the linked VS/FS infrastructure from `!40343` (`pan_nir_prolog_epilog.{c,h}`): track `cull_distance_array_size` alongside `clip_distance_array_size`, share the compact 8-float varying budget, and kill/discard primitives/fragments where cull distances are all negative (or handle vertex/primitive culling in SW GS/prolog). Note: strict primitive-level culling (culling only when *every* vertex of a primitive has `cullDist < 0`, unlike clip distances which interpolate per-fragment) requires `flat`/per-primitive evaluation or SW primitive culling when all-negative semantics differ from fragment interpolation — `!43156` coordinates `pan_fast_link.c` and `va_pack.c` for v10+ enablement.
- **Files to touch:**
  - `src/panfrost/vulkan/panvk_vX_physical_device.c` (`shaderCullDistance`, `maxCullDistances = 8`)
  - `src/panfrost/vulkan/panvk_vX_shader.c`, `csf/panvk_vX_cmd_draw.c`
  - `src/panfrost/compiler/pan_nir_prolog_epilog.{c,h}`, `pan_fast_link.c`, `bifrost/bifrost_nir.c`
- **Performance cost:** Zero cost when shaders do not declare `CullDistance`.
- **Dependencies:** Directly layered on **MR `!40343`** (`shaderClipDistance`).
- **Upstream status:** Active open **MR [`!43156`](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/43156)**.

### geometryShader

- **Difficulty:** **S** (already implemented behind drirc `enable_gs_xfb`; needs default-enablement stabilization)
- **Hardware & Panfrost GL reality:** Bifrost/Valhall/5th-gen Mali GPUs have **no hardware geometry shader stage**. Mesa therefore created shared `src/poly/` (`libpoly` originally extracted from Asahi/Honeykrisp `libagx` via MR [`!41192`](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/41192)) paired with Panfrost compute kernels in `src/panfrost/libpan/geometry.cl` and [`csf/panvk_vX_cmd_draw.c#L772-L850`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/csf/panvk_vX_cmd_draw.c#L772). In upstream `main`, [`panvk_vX_physical_device.c#L316,L1451-L1461`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L316) gates `.geometryShader = instance->drirc.misc.enable_gs_xfb` (`false` by default).
- **Approach:** Rather than writing a new GS engine, test and stabilize the existing `libpoly` CSF path (`PANVK_VS_VARIANT_SW` + compute GS count/emit dispatches using 1x1x1 workgroups with workgroup merging + `poly_heap` allocation) and incorporate bugfixes like open MR `!46383` (`panvk,poly: fix LD_ATTR instance ID divergence in SW VS`). Once CTS pass rate is clean on v10/v12 (`PAN_ARCH >= 10`), flip `enable_gs_xfb` default to `true` (or expose `geometryShader = PAN_ARCH >= 10`) in `00-panvk-defaults.conf` / `panvk_instance.c`.
- **Files to touch:**
  - `src/panfrost/vulkan/panvk_instance.c`, `src/panfrost/vulkan/00-panvk-defaults.conf`, `panvk_vX_physical_device.c` (remove `enable_gs_xfb` gate once stabilized)
  - `src/poly/nir/poly_nir_lower_gs.c`, `src/panfrost/libpan/geometry.cl`, `src/panfrost/vulkan/csf/panvk_vX_cmd_draw.c`
- **Performance cost:** Zero cost when no GS is bound (standard HW `IDVS` fast path). When a GS is active, every draw executes a SW vertex compute dispatch + GS count/emit compute dispatches writing vertex output buffers to a dynamic `poly_heap` before rasterization (`csf/panvk_vX_cmd_draw.c#L780-L783`).
- **Dependencies:** Subqueue compute-before-tiler synchronization and `poly_heap` memory limits (`panvk_cmd_alloc`).
- **Upstream status:** Core merged via [`!44118`](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/44118); follow-up fixes in [`!46383`](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/46383) and draft [`!38401`](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/38401).

### VK_EXT_transform_feedback (transform_feedback)

- **Difficulty:** **L**
- **Hardware & Panfrost GL reality:** Mali CSF/Valhall has **no dedicated hardware stream-out / transform-feedback unit**. Panfrost Gallium (`src/gallium/drivers/panfrost/pan_screen.c#L771-L777` and [`pan_context.c#L918-L973`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/gallium/drivers/panfrost/pan_context.c#L918-L973)) already implements stream output software lowering in GL using [`src/compiler/nir/nir_lower_xfb_to_stores.c`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/compiler/nir/nir_lower_xfb_to_stores.c) (which rewrites `store_output` carrying `io_xfb` metadata into `store_global` memory writes addressed by `(instance_id * num_vertices + raw_vertex_id) * stride + offset`). Asahi Honeykrisp uses the same NIR + compute/VS approach (`hk_physical_device.c#L224`, `hk_cmd_draw.c#L112`).
- **Approach:** Upstream **MR `!43359`** (`panvk: advertise and implement VK_EXT_transform_feedback extension`) implements the full Vulkan extension on `v10+` (`PAN_ARCH >= 10`) without needing a geometry shader for non-GS XFB:
  1. Compile a dedicated `PANVK_VS_VARIANT_XFB` compute shader variant (`panvk_vX_shader.c`) via `nir_io_add_intrinsic_xfb_info` + `pan_nir_lower_xfb` (rewriting `load_raw_vertex_id_pan`/`load_instance_id` to `load_global_invocation_id.{x,y}` and dropping `store_output`), while keeping rasterization on the normal `IDVS` variant.
  2. Emit a `panlib_xfb_scatter_copy` compute kernel (`src/panfrost/libpan/libpan_copy.cl`) for indexed / primitive-restart stream packing, and track CPU-accessible buffer memory in `panvk_buffer.{c,h}` when index buffers require restart decomposition.
  3. Wire `vkCmdBegin/EndTransformFeedbackEXT`, `vkCmdBindTransformFeedbackBuffersEXT`, `vkCmdDrawIndirectByteCountEXT`, and `VK_QUERY_TYPE_TRANSFORM_FEEDBACK_STREAM_EXT` in `csf/panvk_vX_cmd_draw.c` and `csf/panvk_vX_cmd_query.c` (`transformFeedbackQueries = true`).
- **Files to touch:**
  - `src/compiler/nir/nir_lower_xfb_to_stores.c` (component mask offset fix for packed varyings)
  - `src/panfrost/libpan/libpan_copy.cl` (`panlib_xfb_scatter_copy`)
  - `src/panfrost/vulkan/panvk_vX_physical_device.c`, `panvk_vX_shader.c`, `csf/panvk_vX_cmd_draw.c`, `csf/panvk_vX_cmd_query.c`, `panvk_buffer.{c,h}`
- **Performance cost:** Zero cost for draws when transform feedback is inactive. Active XFB launches an extra compute pass (plus scatter-copy for non-trivial index buffers / primitive restart).
- **Dependencies:** Integrates cleanly with existing `panvk` compute dispatch and query pools (`!38547` already landed `VK_EXT_primitives_generated_query` on CSF).
- **Upstream status:** Active open **MR [`!43359`](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/43359)** passing Vulkan CTS 1.4.5.2 on v10+.

### robustImageAccess2

- **Difficulty:** **M**
- **Hardware & Panfrost GL reality:** Upstream PanVK already advertises `VK_EXT_robustness2` (`robustBufferAccess2 = PAN_ARCH >= 11`, `nullDescriptor = PAN_ARCH >= 10` from `!35609`, and core `robustImageAccess = true` at [`panvk_vX_physical_device.c#L442`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L442)), leaving **only `.robustImageAccess2 = false`** at [`panvk_vX_physical_device.c#L645`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L645). `robustImageAccess` v1 permits OOB texel reads to return zero *or* `(0,0,0,1)`, whereas **`robustImageAccess2` strictly requires**:
  1. Out-of-bounds reads/texel fetches on images return `(0, 0, 0, 1)` if the format has no alpha channel (e.g. `R`, `RG`, `RGB`), or `(0, 0, 0, 0)` if the format has alpha (`RGBA` / `A`).
  2. `tg4` / `texelFetch` with `levelbase < minLodInteger` clamps or substitutes exact zero per spec.
  3. Notice PanVK already invokes `nir_lower_robust_access` for SSBOs (`panvk_vX_shader.c#L959`), `v3dv` recently enabled `robustImageAccess2 = true` via merged **MR `!39430`** (`nir_lower_robust_access.c` + `v3d_lower_txf_lod_robustness_instr`), and Honeykrisp handles `robustImageAccess2` in [`hk_shader.c#L693-L709`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/asahi/vulkan/hk_shader.c#L693-L709) and `hk_shader.c#L776-L784`.
- **Approach:** Audit Valhall/5th-gen Mali (`v10`/`v12`) hardware `Texture` / `TEX` / `LEA_IMAGE` OOB behavior against `dEQP-VK.robustness.robustness2.*`:
  - Where Mali hardware returns `(0,0,0,0)` for OOB `R/RG/RGB` `TEX`/`LD_IMAGE` or differs on `sRGB`/packed integer/depth-stencil formats or `minLod`, apply `nir_lower_robust_access` (`vk_robustness` options) with format-based alpha fill (`(0,0,0,1)` vs `(0,0,0,0)`) as done in `v3dv` [!39430](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/39430), plus `texelFetch`/`tg4` bounds & LOD checks where HW descriptor clamping falls short.
  - Flip `.robustImageAccess2 = PAN_ARCH >= 10` (or `true` across supported v10+ after CTS audit) in `panvk_vX_physical_device.c#L645`.
- **Files to touch:**
  - `src/panfrost/vulkan/panvk_vX_physical_device.c` (`robustImageAccess2`)
  - `src/panfrost/vulkan/panvk_vX_shader.c` (`nir_lower_robust_access` options + `vk_pipeline_robustness_state` image handling)
  - `src/compiler/nir/nir_lower_robust_access.c` (only if additional descriptor-format edge cases appear beyond `!39430`)
- **Performance cost:** Zero overhead when a pipeline does not enable `VK_EXT_robustness2` / `robustImageAccess2`. When enabled, small ALU/bounds overhead on `image_load`/`txf`/`tg4` instructions (potentially avoidable wherever HW texture descriptor OOB matches spec).
- **Dependencies:** Independent of GS/XFB/display work; unblocks `vkd3d-proton 3.1` immediately alongside `!43359`.
- **Upstream status:** Not yet enabled in PanVK; clear blueprint exists in merged `v3dv` MR [`!39430`](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/39430) and `hk_shader.c`.

---

## Order of work

Prioritized by **fastest unblocking of DXVK / vkd3d-proton init**, leveraging existing upstream MRs first:

1. **Test/enable `geometryShader` (`enable_gs_xfb=true`) + track `!46383`** (*Immediate*) — Already in Mesa `main` / JimVulkan tree; test on POCO X7 Pro Mali-G720 (`scripts/phone-guest-panvk.sh`) to knock 1 blocker off DXVK immediately.
2. **Pull/rebase & test `shaderClipDistance` (`!40343`) and `shaderCullDistance` (`!43156`)** (*Short-term*) — Active open MRs; eliminates 2 more DXVK blockers without authoring from scratch.
3. **Implement `robustImageAccess2` (modelled on `v3dv` `!39430`)** (*Short/Medium-term*) — Small, self-contained NIR lowering + CTS sweep; resolves 1 of only 2 `vkd3d-proton 3.1` blockers.
4. **Pull/rebase & test `VK_EXT_transform_feedback` (`!43359`)** (*Medium-term*) — Eliminates the final `vkd3d-proton 3.1` blocker and completes Stream Output needed by D3D10/11 apps under DXVK.
5. **Implement `fillModeNonSolid` via `src/poly/`** (*Medium-term*) — Clears wireframe/point mode required by DXVK 2.7.1 without needing DXVK-side requirement patching.
6. **Implement `multiViewport` + `shaderOutputViewportIndex`** (*Longer-term*) — Largest draw/sysval/array refactor in `csf/panvk_vX_cmd_draw.c`; fewest real games strictly depend on `>1` viewport initially.

---

## Upstream strategy

1. **Upstream-first (`gitlab.freedesktop.org/mesa/mesa`), minimal local fork:** Do not carry massive divergent patches permanently inside `patches/panvk-kbase/`. Upstream `panvk` features should be tested against upstream MRs (`!40343`, `!43156`, `!43359`, `!46383`) on Panthor (PC/SBC) and rebasing onto LodOS's JimVulkan MIT kbase build (`scripts/build-panvk-jim-glibc.sh`) strictly for device verification.
2. **Contribute cleanly for unimplemented items (`robustImageAccess2`, `fillModeNonSolid`, `multiViewport`):**
   - For **`robustImageAccess2`**, reuse `nir_lower_robust_access` (`!39430`) and submit an upstream Mesa MR scoped to `src/panfrost/vulkan/` + `v10/v12` CTS results before shipping downstream.
   - For **`fillModeNonSolid`**, follow `src/poly/` conventions established by `!41192`/`!44118` so `honeykrisp` / `panvk` share geometry expansion cleanly.
   - For **`multiViewport`**, split PR #1 (`scissor_array_enable` + `VP_SCISSORS` array upload in `csf/panvk_vX_cmd_draw.c`) from PR #2 (`nir_lower_viewport_transform` indexed sysvals + `maxViewports = 16`).
3. **LodOS MVP stopgap (while MRs mature upstream):** Track upstream MRs cleanly and, if needed for early DXVK bring-up on Mali-G720, document any temporary DXVK relaxation patch in `patches/dxvk/` per `CONTRIBUTING.md` (`UPSTREAM.md` status tracking).
   - Keep `enable_gs_xfb` runtime-configurable via `drirc` (`00-panvk-defaults.conf`) rather than unconditionally hardcoded until CTS regressions on CSF v12 are zeroed.
   - Maintain clean separation between **MIT** userspace compiler/lowering work (`src/panfrost/vulkan/`, `src/poly/`, `src/compiler/nir/`) and the local kbase kernel-node backend (`docs/research/kbase-license.md`) so every feature patch remains upstreamable without kernel UAPI taint.
   - Coordinate shared `src/poly/` or `nir_lower_robust_access` changes with Honeykrisp (`src/asahi/vulkan/`) and Broadcom (`src/broadcom/vulkan/`) maintainers when extending generic lowering passes.

---

## Test plan

Run Vulkan CTS (`vulkan-cts >= 1.4.5.2`) targets per feature on Mali-G720 (`PAN_ARCH=12`) via `vk-guest` / `scripts/phone-guest-panvk.sh` and upstream Panthor CI, plus `tools/vk-gap.py`:

| Feature | Vulkan CTS Test Groups (`dEQP-VK.*`) | Additional Validation |
| :--- | :--- | :--- |
| `fillModeNonSolid` | `dEQP-VK.rasterization.primitives.*`, `dEQP-VK.rasterization.polygon_as_large_points.*` | Dynamic `vkCmdSetPolygonModeEXT` / `LINE` & `POINT` triangle wireframes |
| `multiViewport` | `dEQP-VK.draw.dynamic_state.viewport.*`, `dEQP-VK.spirv_assembly.instruction.graphics.viewport_index.*` | `maxViewports == 16`, scissor array bounds, negative viewport height |
| `shaderClipDistance` | `dEQP-VK.clipping.user_defined.clip_distance.*` | Linked VS/FS cache hit + helper invocation `discard` (`GLSL` / `DXVK`) |
| `shaderCullDistance` | `dEQP-VK.clipping.user_defined.cull_distance.*` | Combined clip+cull `== 8` budget boundaries |
| `geometryShader` | `dEQP-VK.geometry.*` | `drirc` `enable_gs_xfb=true` stability + `!46383` instanced SW VS check |
| `VK_EXT_transform_feedback` | `dEQP-VK.transform_feedback.*`, `dEQP-VK.query_pool.statistics_query.*` | `VK_QUERY_TYPE_TRANSFORM_FEEDBACK_STREAM_EXT` + primitive restart indexed draws |
| `robustImageAccess2` | `dEQP-VK.robustness.robustness2.*` | Format-specific `(0,0,0,1)` vs `(0,0,0,0)` OOB image reads + `tg4` `minLod` |

Final verification gate: capture real `vulkaninfo --json` from PanVK on POCO X7 Pro (`Mali-G720 MC7`), run `python3 -I tools/vk-gap.py <panvk.json> data/vk-requirements/dxvk-2.7.1.json data/vk-requirements/vkd3d-proton-3.1.json`, and confirm `missing=0` (apart from hardware `textureCompressionBC`, which is addressed separately by compute BCn transcoding).

---

## References

- [`src/panfrost/vulkan/panvk_vX_physical_device.c`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L310-L365) — Core 1.0/1.1/1.2 feature flags (`enable_gs_xfb`, `fillModeNonSolid`, `multiViewport`, `shaderClipDistance`, `shaderCullDistance`)
- [`src/panfrost/vulkan/panvk_vX_physical_device.c#L644-L646`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L644-L646) — `VK_EXT_robustness2` (`robustBufferAccess2`, `robustImageAccess2`, `nullDescriptor`)
- [`src/panfrost/vulkan/panvk_vX_physical_device.c#L1004,L1451-L1461`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L1004) — `maxViewports = 1` and GS invocation/output limits
- [`src/panfrost/vulkan/panvk_vX_shader.c#L83-L962`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_shader.c#L954-L962) — Viewport sysvals, `poly` intrinsics, and `nir_lower_robust_access` for SSBOs
- [`src/panfrost/vulkan/csf/panvk_vX_cmd_draw.c#L772-L850`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/csf/panvk_vX_cmd_draw.c#L772-L850) — CSF `prepare_poly` SW VS + compute GS dispatch setup
- [`src/panfrost/vulkan/csf/panvk_vX_cmd_draw.c#L1158-L1235`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/csf/panvk_vX_cmd_draw.c#L1158-L1235) — `prepare_vp`, single `VIEWPORT` CSF register emission, `scissor_array_enable` TODO
- [`src/panfrost/genxml/v12.xml#L1971-L1978`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/genxml/v12.xml#L1971-L1978) — Mali v12 (G720) `Viewport` and `Primitive Flags` hardware descriptors
- [`src/gallium/drivers/panfrost/pan_screen.c#L771-L883`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/gallium/drivers/panfrost/pan_screen.c#L771-L883) — Panfrost GL capabilities (`clip_planes = 0`, `viewport_transform_lowered = true`, streamout caps)
- [`src/gallium/drivers/panfrost/pan_context.c#L918-L973`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/gallium/drivers/panfrost/pan_context.c#L918-L973) — Panfrost GL stream-output target handling
- [`src/compiler/nir/nir_lower_clip.c`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/compiler/nir/nir_lower_clip.c) — Generic NIR user-clip-plane / fragment discard lowering
- [`src/compiler/nir/nir_lower_viewport_transform.c`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/compiler/nir/nir_lower_viewport_transform.c) — Mali-originated NIR viewport coordinate transformation pass
- [`src/compiler/nir/nir_lower_xfb_to_stores.c`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/compiler/nir/nir_lower_xfb_to_stores.c) — Generic NIR software transform-feedback-to-global-stores lowering
- [`src/asahi/vulkan/hk_shader.c#L693-L784`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/asahi/vulkan/hk_shader.c#L693-L784) — Honeykrisp `robustImageAccess2` (`tg4` `minLod`, atomics) and `VIEWPORT` zeroing pass
- [`src/broadcom/vulkan/v3dv_device.c#L333-L482`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/broadcom/vulkan/v3dv_device.c#L333-L482) — `v3dv` feature matrix (`fillModeNonSolid`, `shaderClipDistance`, `robustImageAccess2`)
- **Open & Merged Mesa MRs / Issues**:
  - [`!40343` — panvk: Implement shaderClipDistance](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/40343)
  - [`!43156` — panvk: Advertise shaderCullDistance support](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/43156)
  - [`!43359` — panvk: advertise and implement VK_EXT_transform_feedback extension](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/43359)
  - [`!44118` — panvk/csf: start implementing experimental GS support (merged)](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/44118)
  - [`!41192` — poly: GS/XFB shader lowering changes in preparation for panvk (merged)](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/41192)
  - [`!46383` — panvk,poly: fix LD_ATTR instance ID divergence in SW VS](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/46383)
  - [`!38401` — Draft: Very Draft! Panvk Geometry Shaders](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/38401)
  - [`!43960` — panvk/csf: implement shaderOutputLayer feature (merged)](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/43960)
  - [`!39430` — v3dv: Enable robustImageAccess2 as part of VK_KHR_robustness2 (merged)](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/39430)
  - [`!35609` — panvk/v10+: Implement nullDescriptor support (merged)](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/35609)
  - [`work_items/14818` — panvk: Add support for DX12](https://gitlab.freedesktop.org/mesa/mesa/-/work_items/14818)
