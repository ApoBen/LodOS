# Video R/B swap (T644): why only the FMV path is blue

Read-only research. No code changed. Test case: Alien: Isolation (214490) intro
movies, but the defect is generic to the X11/GDI/Video-sink path.

## SEARCHED

- Our tree: renderer window-texture paths, `setSwapRB` users, Java XServer
  presentation (DRI3 / Present / SHM), guest WSI AHB allocation, launcher env.
- Vendored sources: `third_party/src/GameNative` (renderer + Java), `third_party/src/winlator`
  (Vortek xwindow swapchain), `third_party/src/bionic-vulkan-wrapper` (Mesa "wrapper"
  WSI: `wsi_common_ahardware_buffer.c`, `wsi_common.c`), `third_party/src/hangover/wine/dlls/winegstreamer`.
- Upstream (GitHub API / gh): utkarshdalal/GameNative issues+PRs (hits: #1622
  "Fix R/B channel swap on SurfaceFlinger display renderer", #2130 WMV decoder CLSIDs,
  #9/#10 in winlator), `GameNative/vk-layer-surface-format` (swapchain-format layer),
  `GameNative/proton-wine` commits touching `dlls/winegstreamer`. Web search engines
  were blocked/cancelled from this host, so upstream findings come from the API + local clones.
- PCGamingWiki / Steam layout of Alien: intro movies are `DATA/UI/MOVIES/*_IDENT.USM`
  (CriWare Sofdec2 containers, PC playback via MF/DirectShow -> wine/winegstreamer).

## FINDINGS

### 1. `setSwapRB` only changes window sampling, and it has two opposite effects

`android/app/src/main/java/org/lodos/app/GameActivity.kt:392` turns the switch on.
It is used in exactly two renderer places:

- `android/winlator/src/main/cpp/winlator/VulkanRendererContext.cpp:626`
  (`createWinTexResources`): swaps R/B in the **image view** of the CPU-copied texture.
- `.../VulkanRendererContext.cpp:658,669,698,703` (`importAHBToWinTex`): changes the
  **format label** of the imported AHardwareBuffer (`R8G8B8A8` vs `B8G8R8A8`), identity view.

Effect on the sampled colour (`mem0,mem1,mem2` = first three bytes of the buffer):

| path | image/view | sample | who feeds it |
|---|---|---|---|
| CPU copy (`updateWindowContent`, `:1609`) | B8G8R8A8 + B/R swizzle | `(mem0,mem1,mem2)` | X11/GDI pixels (BGRA memory) |
| AHB import (`:1639`) | `swapRB?R8G8B8A8:B8G8R8A8`, identity | `(mem0,mem1,mem2)` | guest AHB |

Both labelings are only correct for **one** kind of memory. The renderer never
looks at what the buffer actually is, although it already has it:
`AHardwareBuffer_describe(ahb,&desc)` at `:653` and
`VkAndroidHardwareBufferFormatPropertiesANDROID.format` at `:645`.

Final present is identity: the renderer swapchain is created as
`VK_FORMAT_R8G8B8A8_UNORM` (`VulkanRendererContext.cpp:342`), the composite target
uses the same format, and `blitCompositeToSwapchain` (`VulkanRendererLfsg.cpp:214`)
is a plain `vkCmdBlitImage`, so the shader output is what the screen shows.

### 2. Game frames are RGBA AHB, the FMV window is BGRA — hence the split

- The guest Vulkan WSI takes the **blit** path: the AHB is always
  `AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM` and the swapchain image is copied into it
  (`third_party/src/bionic-vulkan-wrapper/src/vulkan/wsi/wsi_common_ahardware_buffer.c:263-273`
  and `:334-336`, copy at `third_party/src/bionic-vulkan-wrapper/src/vulkan/wsi/wsi_common.c:2104`).
  Measured in T469 a-swaprb: `desc.format=1` (RGBA) for every colortest buffer.
  So DXVK/game content needs the RGBA label -> `setSwapRB(true)` is right for it
  (COLORTEST 255,0,0 both phases).
- Everything drawn through X11 core requests does **not** come through that WSI:
  - window content upgraded by Present gets a `GPUImage` AHB
    (`android/winlator/src/main/java/com/winlator/xserver/extensions/PresentExtension.java:372,381`)
    which is allocated as `HAL_PIXEL_FORMAT_BGRA_8888` = format 5
    (`android/winlator/src/main/cpp/extras/gpu_image.c:18,79`), and X11 pixels are
    written straight into it; XPutImage/CopyArea pixels are `0x00RRGGBB`
    (visual masks `android/winlator/src/main/java/com/winlator/xserver/PixmapManager.java:13`),
    i.e. bytes B,G,R,A.
  - or it is a plain SHM drawable -> `nativeUpdateWindowContent` CPU path
    (`VulkanRenderer.java:695-710`, `:775-779`) with the same BGRA bytes.

  With the global `setSwapRB(true)` both of these get re-swapped (BGRA labelled as
  RGBA, or B/R view swizzle) -> R and B inverted. That is exactly the Alien Fox/
  AMD logos.

### 3. Which path the intro movie uses

`GST_PLUGIN_FEATURE_RANK=ximagesink:3000` and `WINE_GST_NO_GL=1`
(`android/winlator/src/main/java/com/winlator/xenvironment/components/BionicProgramLauncherComponent.java:377,389`)
force winegstreamer's MF/DirectShow video sink to GStreamer **ximagesink**, which
paints frames with XPutImage into a Wine (X11) window - i.e. the BGRA path above,
not DXVK's swapchain. That is why only the videos are swapped. (Inference from
code + the symptom; a one-line `RLOG` of `desc.format` in `importAHBToWinTex`
confirms format 5 vs 1 on the phone in a single run.)

### 4. Upstream

- Upstream GameNative never calls `setSwapRB` (`VulkanRenderer.java:830` is the API,
  no caller in `third_party/src/GameNative`). Their renderer therefore assumes every
  window AHB is BGRA, which is what `GPUImage` allocates; their WSI normally exports
  BGRA AHBs directly.
- GameNative PR #1622 ("Fix R/B channel swap on SurfaceFlinger display renderer")
  documents the same convention: guest window content is BGRA; only the direct
  scan-out path needed an explicit swizzle.
- `GameNative/vk-layer-surface-format` is a swapchain-format-steering layer for the
  same class of bug. It cannot help here: steering the surface format does not
  change the fact that this wrapper always exports RGBA AHBs (blit path), so the game
  path would still need RGBA while the X11 path stays BGRA.

## RECIPE (smallest correct change, upstream code shape)

1. `android/winlator/src/main/cpp/winlator/VulkanRendererContext.cpp:658,669,698,703`
   - label each AHB by its own format instead of the global flag:
   `VkFormat f = (desc.format == AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM) ? VK_FORMAT_R8G8B8A8_UNORM : VK_FORMAT_B8G8R8A8_UNORM;`
   (or `fmtP.format` when non-zero) and use `f` in `ef.externalFormat`, `ii.format`,
   `vef.externalFormat`, `vi.format`. RGBA-blit game AHBs stay RGBA (COLORTEST
   unchanged), `GPUImage` video/GDI AHBs are read as BGRA again.
2. `VulkanRendererContext.cpp:626` - drop the `swapRB` swizzle; the CPU copy is
   always X11 BGRA and the B8G8R8A8 image already reads it correctly.
3. `android/app/src/main/java/org/lodos/app/GameActivity.kt:392` - remove
   `setSwapRB(true)` (no remaining caller decides anything globally).
4. The renderer is a **prebuilt** that gradle only imports
   (`android/winlator/src/main/cpp/CMakeLists.txt:4-5`), so 1-2 need a rebuild of
   `libvulkan_renderer.so` from `android/winlator/src/main/cpp/winlator/*`
   (target `vulkan_renderer`, `third_party/src/GameNative/app/src/main/cpp/CMakeLists.txt:52`)
   and a drop-in replacement of `android/winlator/src/main/jniLibs/arm64-v8a/libvulkan_renderer.so`,
   or adding those sources to the gradle CMake.

Verify on phone: `scripts/phone-colortest.sh` still `255,0,0`/`255,0,0`; Alien intro
Fox/AMD logos normal; the X11 desktop/background (CPU path) also normal.

VERDICT: Label each imported AHB by AHardwareBuffer_Desc.format (RGBA-vs-BGRA) in VulkanRendererContext.cpp:658,669,698,703 instead of the global setSwapRB, make createWinTexResources:626 identity, drop GameActivity.kt:392 setSwapRB(true), then rebuild the prebuilt libvulkan_renderer.so.
