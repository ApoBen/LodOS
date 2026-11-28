# PanVK (Mesa main) vs DXVK 2.7.1 / vkd3d-proton 3.1 on Mali-G720 (T219)

## Summary

Running `tools/vk-gap.py` against the proprietary Mali-G720 MC7 blob (`docs/research/mali-g720-vk.json`) reports `init=no` for both **DXVK 2.7.1** (`missing=9 unknown=1`) and **vkd3d-proton 3.1** (`missing=7 unknown=2`). Inspecting upstream Mesa `main` PanVK (`PAN_ARCH == 12`, 5th-gen Valhall/CSF Mali-G720) shows that PanVK already closes **every extension gap** DXVK hits on the blob (`VK_EXT_robustness2` + `robustBufferAccess2` + `nullDescriptor`, `VK_KHR_pipeline_library`, `VK_KHR_maintenance5`/`6`, and `VK_EXT_vertex_attribute_divisor`), upgrading API support to **Vulkan 1.4**.

However, neither translation layer can initialize out-of-the-box yet on upstream PanVK `main` for Mali-G720:
- **DXVK 2.7.1**: `VERDICT dxvk-2.7.1 init=no missing=6 unknown=0` — all 4 required extensions are supported (assuming WSI is built in), but 6 core Vulkan 1.0 features remain missing or disabled by default: `fillModeNonSolid`, `geometryShader` (behind drirc `enable_gs_xfb`), `multiViewport`, `shaderClipDistance`, `shaderCullDistance`, and `textureCompressionBC` (absent in Mali-G720 MC7 hardware).
- **vkd3d-proton 3.1**: `VERDICT vkd3d-proton-3.1 init=no missing=2 unknown=0` — down from 7 missing + 2 unknown on the blob to only **2** missing items: `VK_EXT_transform_feedback` and `robustImageAccess2`.

---

## Method

1. Ran `python3 -I tools/vk-gap.py docs/research/mali-g720-vk.json data/vk-requirements/dxvk-2.7.1.json data/vk-requirements/vkd3d-proton-3.1.json` to extract every `MISSING` and `UNKNOWN` item on the Mali-G720 proprietary blob.
2. Read upstream Mesa `main` source directly from `gitlab.freedesktop.org/mesa/mesa`:
   - Extension table, feature struct, and API version dispatch in [`src/panfrost/vulkan/panvk_vX_physical_device.c`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L37-L835)
   - Architecture support (`case 10/12/13`) and compressed format probing in [`src/panfrost/vulkan/panvk_physical_device.c`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_physical_device.c#L400-L463)
   - Feature matrix in [`docs/features.txt`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/docs/features.txt#L498-L720)
3. Constructed `docs/research/panvk-features-g720.json` for `PAN_ARCH == 12` (Mali-G720 MC7, WSI enabled, default drirc `enable_gs_xfb=false`, hardware `textureCompressionBC=false` per `docs/research/mali-g720-vk.json`) and re-ran `tools/vk-gap.py`.

Important build-config caveat for LodOS: `panvk_vX_physical_device.c` gates `VK_KHR_swapchain` behind `#ifdef PANVK_USE_WSI_PLATFORM` ([`panvk_vX_physical_device.c#L124-L133`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L124-L133)). LodOS's current PanVK cross-builds (`scripts/build-panvk-jim-glibc.sh`, `scripts/build-panvk-kbase-glibc.sh`) pass `-Dplatforms=`, so Wayland WSI (`-Dplatforms=wayland`) must be enabled before DXVK/vkd3d-proton can create swapchains.

---

## Item table

Every `MISSING` / `UNKNOWN` item from the Mali-G720 blob run, plus additional PanVK-specific gaps affecting DXVK 2.7.1 and vkd3d-proton 3.1 (`PAN_ARCH == 12`):

| item | blob (G720) | PanVK main (G720 / v12) | since / notes | evidence |
| :--- | :--- | :--- | :--- | :--- |
| `VK_EXT_robustness2` (ext) | MISSING | **YES** (`PAN_ARCH >= 10`) | Mesa 25.2+/25.3 (also `VK_KHR_robustness2`) | [`panvk_vX_physical_device.c#L210`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L210), [`features.txt#L696`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/docs/features.txt#L696) |
| `robustBufferAccess2` (feat) | MISSING | **YES** (`PAN_ARCH >= 11`) | Mesa 25.3 (`panvk: Exposes robustBufferAccess2 on v11+`) | [`panvk_vX_physical_device.c#L644`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L644) |
| `nullDescriptor` (feat) | MISSING | **YES** (`PAN_ARCH >= 10`) | Mesa 25.2+ | [`panvk_vX_physical_device.c#L646`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L646) |
| `robustImageAccess2` (feat) | MISSING | **NO** (`false`) | Required by vkd3d-proton 3.1; optional in DXVK | [`panvk_vX_physical_device.c#L645`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L645) |
| `VK_KHR_pipeline_library` (ext) | MISSING | **YES** (`true`) | Mesa 25.x (also `VK_EXT_graphics_pipeline_library`) | [`panvk_vX_physical_device.c#L97`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L97), [`features.txt#L578`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/docs/features.txt#L578) |
| `VK_EXT_vertex_attribute_divisor` (ext) | MISSING (only KHR) | **YES** (`true`) | Both EXT and KHR exposed; Vulkan 1.4 | [`panvk_vX_physical_device.c#L232`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L232), [`features.txt#L716`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/docs/features.txt#L716) |
| `vertexAttributeInstanceRateDivisor` (feat) | MISSING (ext mismatch) | **YES** (`true`) | Core in Vulkan 1.4 | [`panvk_vX_physical_device.c#L474`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L474) |
| `vertexAttributeInstanceRateZeroDivisor` (feat) | MISSING (ext mismatch) | **YES** (`true`) | Core in Vulkan 1.4 | [`panvk_vX_physical_device.c#L475`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L475) |
| `maintenance5` (feat) | UNKNOWN | **YES** (`true`) | Core in Vulkan 1.4 (`VK_KHR_maintenance5`) | [`panvk_vX_physical_device.c#L86`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L86), [`panvk_vX_physical_device.c#L478`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L478), [`features.txt#L531`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/docs/features.txt#L531) |
| `maintenance6` (feat) | UNKNOWN | **YES** (`true`) | Core in Vulkan 1.4 (`VK_KHR_maintenance6`, up to `maintenance11`) | [`panvk_vX_physical_device.c#L87`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L87), [`panvk_vX_physical_device.c#L479`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L479), [`features.txt#L532`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/docs/features.txt#L532) |
| `fillModeNonSolid` (feat) | MISSING | **NO** (`false`) | No HW polygon wireframe mode on Mali; needs lowering | [`panvk_vX_physical_device.c#L325`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L325) |
| `multiViewport` (feat) | MISSING | **NO** (`false`) | `shaderOutputViewportIndex = false` as well | [`panvk_vX_physical_device.c#L330`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L330), [`panvk_vX_physical_device.c#L437`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L437) |
| `shaderClipDistance` (feat) | MISSING | **NO** (`false`) | Needs NIR clip-plane lowering | [`panvk_vX_physical_device.c#L354`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L354) |
| `shaderCullDistance` (feat) | MISSING | **NO** (`false`) | Needs NIR cull-distance lowering | [`panvk_vX_physical_device.c#L355`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L355) |
| `textureCompressionBC` (feat) | MISSING | **NO on G720** (`has_texture_compression_bc`) | Queried from HW `pan_query_compressed_formats`; G720 MC7 lacks BC1–BC7 | [`panvk_vX_physical_device.c#L292-L300`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L292-L300), [`panvk_vX_physical_device.c#L334`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L334) |
| `geometryShader` (feat) | OK (on blob) | **PARTIAL (off by default)** | Gated behind `drirc.misc.enable_gs_xfb` (compute/libpoly GS path) | [`panvk_vX_physical_device.c#L316`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L316) |
| `VK_EXT_transform_feedback` (ext) | OK (on blob) | **NO** (not advertised) | Absent from PanVK ext table; `panvk` absent from `features.txt` | [`features.txt#L714`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/docs/features.txt#L714), [`panvk_vX_physical_device.c#L628`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L628) |

---

## DXVK verdict

Command: `python3 -I tools/vk-gap.py docs/research/panvk-features-g720.json data/vk-requirements/dxvk-2.7.1.json`

```text
DEVICE Mali-G720 MC7 (PanVK Mesa main, PAN_ARCH=12, WSI enabled) apiVersion=1.4 exts=116 feats=60
MISSING feat fillModeNonSolid
MISSING feat geometryShader
MISSING feat multiViewport
MISSING feat shaderClipDistance
MISSING feat shaderCullDistance
MISSING feat textureCompressionBC
VERDICT dxvk-2.7.1 init=no missing=6 unknown=0
```

Compared to the Mali blob (`missing=9 unknown=1`), PanVK resolves all extension blockers (`VK_EXT_robustness2`, `VK_KHR_pipeline_library`, `VK_KHR_maintenance5`, plus `robustBufferAccess2`, `nullDescriptor`, `maintenance5`), but regresses on `geometryShader` (unless `enable_gs_xfb` is enabled in drirc) and still shares the Mali hardware feature gaps (`textureCompressionBC`, `fillModeNonSolid`, `multiViewport`, `shaderClipDistance`, `shaderCullDistance`).

---

## vkd3d-proton verdict

Command: `python3 -I tools/vk-gap.py docs/research/panvk-features-g720.json data/vk-requirements/vkd3d-proton-3.1.json`

```text
MISSING ext VK_EXT_transform_feedback
MISSING feat robustImageAccess2
VERDICT vkd3d-proton-3.1 init=no missing=2 unknown=0
```

Compared to the Mali blob (`missing=7 unknown=2`), PanVK closes `VK_EXT_robustness2` (`robustBufferAccess2`, `nullDescriptor`), `VK_EXT_vertex_attribute_divisor` (`vertexAttributeInstanceRateDivisor`, `vertexAttributeInstanceRateZeroDivisor`), `maintenance5`, and `maintenance6`. Only `VK_EXT_transform_feedback` (plus its `transformFeedbackQueries` property checked in `vkd3d-proton` `device.c:2502`) and `robustImageAccess2` remain hard blockers. Note: `vkd3d-proton` also checks `storageTexelBufferOffsetSingleTexelAlignment` / `uniformTexelBufferOffsetSingleTexelAlignment` properties, which must be verified in a real device `vulkaninfo` dump once PanVK runs on phone.

---

## Gaps and options

| Gap | Affects | Emulate in PanVK / Mesa? | DXVK / vkd3d workaround? | Assessment |
| :--- | :--- | :--- | :--- | :--- |
| `textureCompressionBC` | DXVK | Yes: compute BC1–BC7 -> RGBA8/ASTC decompression (as `bionic-vulkan-wrapper` / Mesa `vk_texcompress_etc2` style or compute shader pass). | No config flag in stock DXVK 2.7.1; requires either a Vulkan layer (e.g. BCn compute decode layer) or Mesa PanVK compute decode. | **Highest priority** — almost every D3D9–D3D11 game uses BC1/BC3/BC5/BC7 textures. |
| `geometryShader` | DXVK | Already wired behind `instance->drirc.misc.enable_gs_xfb` in Mesa `main` (compute/libpoly emulation). | Can test enabling `enable_gs_xfb=true` via drirc once PanVK runs on phone; verify stability/CTS. | **Quickest win** — test upstream drirc knob first. |
| `shaderClipDistance` / `shaderCullDistance` | DXVK | Yes: NIR lowering (emulate clip planes via fragment `discard` / varyings; cull via primitive discard in compute/GS). | DXVK 2.7.1 marks both `require=true`; relaxing `require` in a small DXVK patch allows games that do not use user clip planes to boot, with visual glitches if a game uses clip planes. | Medium effort upstream in PanVK; easy stopgap patch in DXVK for early bring-up. |
| `fillModeNonSolid` | DXVK | Partial: wireframe line expansion via compute/GS (`libpoly`). | Most games only use solid fill; relaxing `require=true` in DXVK lets them init safely (wireframe debug overlays render solid). | Low risk to relax in DXVK initially; track upstream `libpoly` work. |
| `multiViewport` | DXVK | Partial: multi-pass or GS/viewport-index lowering (Mali HW lacks multi-viewport). | Few D3D11 games require >1 simultaneous viewport (mostly VR/shadow cascades); relaxing `require=true` in DXVK unblocks single-viewport games. | Relax in DXVK for MVP; keep tracked as known limit. |
| `robustImageAccess2` | vkd3d-proton | Needs PanVK image descriptor / shader bounds clamping to guarantee exact zero/swizzle OOB reads (`robustImageAccess` v1 is already `true` at [`panvk_vX_physical_device.c#L442`](https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/panfrost/vulkan/panvk_vX_physical_device.c#L442)). | Can test patching vkd3d-proton `device.c:2640` to fall back to `robustImageAccess`, with OOB correctness risk. | Upstream PanVK work needed for strict D3D12 compliance. |
| `VK_EXT_transform_feedback` | vkd3d-proton | Requires compute-emulated XFB (`libpoly` / `enable_gs_xfb` evolution in PanVK). | Hard fail in `vkd3d-proton` `device.c:2502` (`transformFeedbackQueries`). Only relaxable for D3D12 apps that never use Stream Output. | Keep DXVK (D3D9–D3D11) ahead of vkd3d-proton (D3D12) for Mali MVP. |
| `VK_KHR_swapchain` (`-Dplatforms=`) | DXVK, vkd3d-proton | Already implemented in PanVK (`panvk_wsi.c`) when built with `-Dplatforms=wayland`. | None — must rebuild PanVK with Wayland WSI enabled for guest apps. | Build-flag fix in `scripts/build-panvk-jim-glibc.sh`. |

---

## Recommended next tasks

1. **Capture real PanVK `vulkaninfo --json` on POCO X7 Pro (Mali-G720)**: Run `tools/vkprobe` / `vulkaninfo --json` against the `scripts/build-panvk-jim-glibc.sh` build on device, replace `docs/research/panvk-features-g720.json` with real hardware output (verifying `PAN_ARCH=12` features, texel alignment properties, and `enable_gs_xfb=true` behavior).
2. **Enable Wayland WSI in PanVK glibc build**: Update `scripts/build-panvk-jim-glibc.sh` to build with `-Dplatforms=wayland` so `VK_KHR_swapchain` and `VK_KHR_wayland_surface` are exposed to Zink, DXVK, and vkd3d-proton.
3. **BCn texture decompression layer / PanVK compute pass**: Reuse the MIT compute BC1–BC7 shaders (`bionic-vulkan-wrapper` / Hans-Kristian Arntzen & Lee Gao, recorded in `THIRD_PARTY.md`) as a guest Vulkan layer or PanVK lowering so `textureCompressionBC` is available on Mali-G720.
4. **DXVK 2.7.1 Mali-compat bring-up patch**: Prepare a documented patch under `patches/dxvk/` relaxing `fillModeNonSolid`, `multiViewport`, and optionally `shaderClipDistance`/`shaderCullDistance` (plus testing `enable_gs_xfb=true`) to validate Hades / D3D11 rendering on PanVK.
5. **Track upstream PanVK `libpoly` / `robustImageAccess2` MRs**: Monitor [`gitlab.freedesktop.org/mesa/mesa`](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests?scope=all&state=opened&search=panvk) for `VK_EXT_transform_feedback`, `robustImageAccess2`, and `shaderClipDistance` support before prioritizing D3D12 (`vkd3d-proton`) on Mali.
