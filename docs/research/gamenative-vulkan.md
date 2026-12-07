# GameNative Vulkan wrapper X11 WSI (T421)

Inspected GameNative's Mesa wrapper source at `GameNative/mesa@9f7cb624fe2186d9bcb3f1cb099b4312c1c4c092` (`wrapper-25`, current branch HEAD during inspection). GameNative's wrapper ships Mesa's Vulkan WSI; its X11 implementation is not a custom XPutImage presenter.

WRAPPER_REPO=GameNative/mesa@9f7cb62
WSI_PATH=src/vulkan/wsi/wsi_common_x11.c:x11_present_to_x11
NEEDS_DRI3=yes
SHM_FALLBACK=no
ENV=DISPLAY=:0; LD_LIBRARY_PATH=<imagefs>/usr/lib:/system/lib64[:<wine>/lib]; VK_LAYER_PATH=<imagefs>/usr/lib/arm64-v8a/explicit_layer.d:<imagefs>/usr/lib/arm64-v8a/implicit_layer.d (plus GameNative Box64/Wine vars in gamenative-reuse.md); launcher does not set a general VK_ICD_FILENAMES for X11
FILES=<Bionic imagefs>/usr/lib/libvulkan_wrapper.so and its wrapper ICD JSON from the selected wrapper archive; Android /system/lib64/libvulkan.so and vendor Vulkan driver stay on Android's system paths and must be visible to the Bionic process
VERDICT=blocker: hardware system-driver swapchain needs DRI3/Present; XPutImage is reachable only for Mesa software WSI

Source evidence (paths are relative to the pinned wrapper source):

- `src/vulkan/wsi/wsi_common_x11.c:343-367` discovers MIT-SHM shared pixmaps only inside a guard that requires DRI3, Present, and `HAVE_X11_DRM`; MIT-SHM by itself does not enable the shared-pixmap route.
- `src/vulkan/wsi/wsi_common.c:94` sets software WSI only for a software device or the `MESA_VK_WSI_DEBUG=sw` debug override. A system Mali hardware driver does not satisfy either condition by default.
- `src/vulkan/wsi/wsi_common_x11.c:1500-1504,1520-1560` implements the software fallback with CPU-mapped image memory and `xcb_put_image` (ordinary XPutImage-style upload).
- `src/vulkan/wsi/wsi_common_x11.c:1716-1728` selects that fallback only when `wsi->sw && !has_mit_shm`; otherwise it dispatches to DRI3 and, when compiled without DRI3 support, marks that path unreachable.
- `src/vulkan/wsi/wsi_common_x11.c:2101-2117` shows the SHM pixmap allocation is also tied to software WSI and the DRM-guarded route.
- GameNative launcher environment and its lack of a general ICD filename override are documented from `BionicProgramLauncherComponent` in `gamenative-reuse.md:29-32`.

For a MIT-SHM-only X server, forcing Mesa software WSI (`MESA_VK_WSI_DEBUG=sw`) may make the copy fallback applicable, but it would no longer render through the system Mali driver; it is not a D48/D51 solution. Smallest viable option for the intended hardware path is host-side DRI3/Present backed by an importable DRM device. Otherwise implement explicit readback/copy to XPutImage in the wrapper; this is a wrapper change and carries full-frame CPU-copy cost.

## X server DRI3 (T422)

GN_XSERVER=app/src/main/java/com/winlator/xserver/XServer.java (Java in GameNative APK; renderer view is app/src/main/java/com/winlator/widget/XServerRendererView.java)
GN_DRI3=app/src/main/java/com/winlator/xserver/extensions/DRI3Extension.java:124-165
GN_PRESENT=app/src/main/java/com/winlator/xserver/extensions/PresentExtension.java:300-315; app/src/main/java/com/winlator/xserver/XServer.java:390-398
XWAYLAND_PC_EXT=Present,MIT-SHM (DRI3 absent; DISPLAY=:77 via scripts/pc-gamemode.sh --game-mode)
TERMUX_X11_DRI3=yes
OPTIONS=A: embed GameNative Java X server and its EGL/AHB renderer in DisplayActivity; B: port Termux-X11 Lorie DRI3/AHB server support into rootful Xwayland; C: wrapper readback->XPutImage
PICK=C - smallest T410 path because current Xwayland has no DRI3; the copy/upload is slower but avoids integrating another complete server and its renderer.
LICENSE=GameNative GPL-3.0-or-later (third_party/src/GameNative/LICENSE); termux-x11 GPL-3.0 (third_party/src/termux-x11/LICENSE); both compatible with GPL-3.

GameNative's X server is not Xwayland or Termux-X11: `XServer.setupExtensions` registers both custom Java DRI3 and Present handlers. Its DRI3 PixmapFromBuffers request reads one ancillary fd and recognizes modifier 1255 as the AHardwareBuffer socket transport; it wraps that as AHBImage/GPUImage, creates a drawable and installs it as a pixmap texture (`DRI3Extension.java:124-165`). `GPUImage` receives the fd as a hardware buffer, creates an EGL image for its GL texture, and does not copy through CPU memory (`GPUImage.java:32-57,61-64`). The app's renderer view is an Android view interface (`XServerRendererView.java:8-20`); Present selects/queues the pixmap for that app renderer (`PresentExtension.java:300-315`). This is the relevant mechanism, but reusing it means integrating the server and renderer within DisplayActivity, not launching its server as a standalone X11 binary.

Termux-X11's server-side analogue is in `lorie/src/main/cpp/lorie/InitOutput.c`: DRI3 is initialized when enabled and Present is initialized on the screen (`InitOutput.c:813-825`); its flip callback makes the imported buffer GPU-sampleable and registers it for the Android activity (`InitOutput.c:945-963`). `loriePixmapFromFds` handles raw mappable fds and the special AHardwareBuffer socket modifier, importing the latter as a LorieBuffer (`InitOutput.c:1108-1148`). `gh search repos "xserver dri3 android ahardwarebuffer" --sort updated` returned no repository results; additionally inspected `termux/termux-x11` via `gh api repos/termux/termux-x11`, which reports GPL-3.0. It implements DRI3, unlike this PC Xwayland configuration. PC extension evidence was captured while the script-owned server was alive using `DISPLAY=:77 xdpyinfo -queryExtensions`: `Present`, `MIT-SHM`, with no `DRI3`; the script then exited and cleaned up its child processes.

## Wrapper sw WSI (T424)

WRAPPER_SW_HONORED=yes
SW_MEM=linear tiling; dedicated image allocation selects HOST_COHERENT memory (therefore host visible); no-blit CPU WSI path
MALI_LINEAR_HOSTVIS=yes
GN_AHB_DRI3=src/vulkan/wsi/wsi_common_x11.c:2140

`wrapper_physical_device.c:371-375` calls shared `wsi_device_init` with default options; no wrapper-specific option suppresses `sw`. `wsi_common.c:85-99` parses `MESA_VK_WSI_DEBUG` directly and sets `wsi->sw` for the `sw` value. In the software CPU-image path, `wsi_common.c:2363-2367` forces linear tiling and selects `wsi_create_cpu_linear_image_mem`; that allocator chooses a `HOST_COHERENT` type from image requirements (`wsi_common.c:2238-2268`). The Mali dump has memory type flags `0x7` (device local, host visible, host coherent) and linear RGBA format features, hence the recorded yes.

Under the `__TERMUX__` build, `wsi_common_x11.c:2134-2142` sends the AHardwareBuffer native handle over a Unix socket and uses the other socket endpoint as the DRI3 fd; `wsi_common_x11.c:2157-2174` then sends that fd and modifier in `PixmapFromBuffers` (modifier 1255 is assigned by `wsi_common_android.c:186-188`). GameNative's X server handler at `DRI3Extension.java:124-165` must implement DRI3 v1.2 `PixmapFromBuffers` and recognize modifier 1255 as this socket transport, receiving the AHardwareBuffer handle and importing it as a pixmap. It also needs compatible dimensions, plane/stride metadata, and the AHB-backed rendering/import path; a generic dma-buf DRI3 importer cannot interpret the socket payload as an ordinary dma-buf.

## SW WSI on no-DRI3 X (T423)

Measured by runner accept on the PC (real GPU); implementer sandbox had no GPU, so its first draft was replaced (coord review 12-03).
DEVICE=Intel(R) Arc(tm) A750 Graphics (DG2) DiscreteGpu, Mesa 26.2.7
FPS=1716.27 (300 frames, vkcube, MESA_VK_WSI_DEBUG=sw)
EXT=BIG-REQUESTS,Composite,DAMAGE,DOUBLE-BUFFER,GLX,Generic,MIT-SCREEN-SAVER,Present,RANDR,RECORD,RENDER,SHAPE,SYNC,X-Resource,XC-MISC,XFIXES,XFree86-VidModeExtension,XINERAMA,XInputExtension,XKEYBOARD,XTEST,XVideo,XWAYLAND (no DRI3, no MIT-SHM)
PNG=docs/screens/T423-swwsi.png
RENDERS_ON_GPU=yes

`MESA_VK_WSI_DEBUG=sw` changes only the WSI path: rendering stays on the hardware device, and frames are presented with `xcb_put_image`. This corrects T421's claim. MIT-SHM must stay off on the X server, because `wsi->sw && !has_mit_shm` is the condition for the put_image fallback.
