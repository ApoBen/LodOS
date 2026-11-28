# Turnip probe on Tab S9 Ultra

The T137 standalone probe loaded `libvulkan_freedreno.so` directly with
`dlopen`, without the Android system Vulkan loader. On the Tab S9 Ultra, with
`TU_DEBUG` unset, it reported:

```text
DEVICE name=Turnip Adreno (TM) 740 api=1.4.354 driverVersion=0x6802005 vendor=0x5143
DEVICE_OK
RC=0
```

The probe created a Vulkan device and queue, allocated 1 MiB of host-visible
memory, mapped it, wrote to it, and unmapped it. This confirms that this Turnip
build can initialize the tablet's Adreno 740 through the direct ICD entry
points. It does not yet exercise rendering or presentation.

The probe ran as the `shell` user from `/data/local/tmp/lodos-turnip`. No
SELinux denial or permission error appeared in the probe output. This only
checks the shell context; an app or proot guest may have different access and
library-loading constraints. Direct `dlopen` avoids the system loader's ICD
selection, while the driver still needs its dependent libraries to resolve in
the process environment.

## Compute

The probe compiled `fill.comp` to embedded SPIR-V and dispatched 16 workgroups
of 64 invocations, writing `2*i+1` into a 1024-uint host-visible coherent
storage buffer. On the Tab S9 Ultra it reported:

```text
DEVICE name=Turnip Adreno (TM) 740 api=1.4.354 driverVersion=0x6802005 vendor=0x5143
COMPUTE_OK sum=1048576 ms=7.682
RC=0
```

The CPU readback sum matches the expected `1024^2`. The original no-argument
probe path also returned `DEVICE_OK` with `RC=0`.

## Next step

Run Zink over Turnip in the proot guest, then validate an actual rendered frame
and the guest's access to the driver and its dependencies.

## Guest glibc (T144)

In Debian trixie arm64 under proot on the Tab S9 Ultra, `vulkaninfo --summary`
with `VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lodos_freedreno_icd.json`
reported:

```text
Vulkan Instance Version: 1.4.309
GPU0:
    apiVersion         = 1.4.354
    driverVersion      = 26.2.5
    vendorID           = 0x5143
    deviceName         = Turnip Adreno (TM) 740
    driverID           = DRIVER_ID_MESA_TURNIP
    driverInfo         = Mesa 26.2.5 (git-ddaf85e353)
```

The guest glibc compute probe loaded the ICD directly and completed the same
1024-value dispatch as T141:

```text
DEVICE name=Turnip Adreno (TM) 740 api=1.4.354 driverVersion=0x6802005 vendor=0x5143
COMPUTE_OK sum=1048576 ms=9.960
```

The measured guest dispatch took 9.960 ms, compared with 7.682 ms in T141's
tablet bionic probe. Both returned the expected sum, showing the proot guest
can open KGSL and execute the compute workload through glibc Turnip.

## glibc KGSL build (T143)

`scripts/build-turnip-glibc.sh` builds the same pinned Mesa `mesa-26.2.5`
revision (`ddaf85e353442d9d7f192fdcf1823e652e3f2ee3`) used by the Android
build. It cross compiles within `build/pc-rootfs` using Debian's
`aarch64-linux-gnu` toolchain and arm64 development packages. The Meson
configuration selects `-Dvulkan-drivers=freedreno -Dfreedreno-kmds=kgsl`,
disables Gallium, platforms, GLX, EGL, GBM, and LLVM, and uses release mode.
The existing ICD entry point export patch is applied to the shared checkout.

The staged output is `build/turnip-glibc/libvulkan_freedreno.so` (16 MiB); its
ICD file uses `/usr/lib/aarch64-linux-gnu/lodos/libvulkan_freedreno.so` as
`library_path`. `readelf` reports ELF64 AArch64 and these `DT_NEEDED` entries:
`libz.so.1`, `libzstd.so.1`, `libexpat.so.1`, `libstdc++.so.6`, `libm.so.6`,
`libgcc_s.so.1`, and `libc.so.6`. Acceptance checks also confirm the exported
`vk_icdGetInstanceProcAddr` and the KGSL KMD string, with no Android-only
dependencies. Runtime loading on the tablet is covered by T144.


## Guest zink GLES (T151)

Guest: Debian trixie arm64 proot on the tablet. Mesa zink over the glibc Turnip ICD
(`VK_ICD_FILENAMES`, `MESA_LOADER_DRIVER_OVERRIDE=zink`, `GALLIUM_DRIVER=zink`, `EGL_PLATFORM=surfaceless`, `/dev/kgsl-3d0` bound).

```text
RENDERER zink Vulkan 1.4(Turnip Adreno (TM) 740 (MESA_TURNIP))
EXT 1 1
CASE rgba_linear center=255,0,0,255 glerr=0x0000
CASE rgba_mipdefault center=0,0,0,255 glerr=0x0000
CASE bgra_linear center=255,0,0,255 glerr=0x0000
CASE bgra_rowlength center=255,0,0,255 glerr=0x0000
CASE bgra_subimage center=255,0,0,255 glerr=0x0000
CASE rgbx_shader center=255,0,0,255 glerr=0x0000
CASE solid_shader center=255,0,0,255 glerr=0x0000
```

## GLES bench (T161)

glesprobe `--bench 600`: 1280x720 RGBA8 FBO, 8 blended fullscreen textured quads/frame, glFinish every 60 frames.

```text
RENDERER zink Vulkan 1.4(Turnip Adreno (TM) 740 (MESA_TURNIP))
EXT 1 1
BENCH frames=600 ms=557.1 fps=1077.0 mpix_s=7940
```

## wlroots aarch64 (T165)

wlroots 0.18.2 (`cda69b6`, same as PC T090/T096) + `patches/wlroots/0001-lodos-nodrm-gles2-shm-readback.patch`, built natively in the tablet guest (Debian trixie arm64 proot) with `scripts/tablet-wlroots-build.sh`. Options: `-Dbackends=drm,libinput -Dxwayland=enabled -Drenderers=gles2,vulkan`, install prefix `/opt/wlr-lodos`.

- Build time: 92 s (ninja 336/336, guest reports 6 CPUs).
- Exported `wlr_` symbols: 762 (`nm -D --defined-only`).
- Library: `/opt/wlr-lodos/lib/libwlroots-0.18.so` (ARM aarch64); `PATCH_SHA` = patch sha256; `LODOS_WLR_NODRM` present.
- Notes: first run failed only at install-path lookup (meson default libdir is `lib/aarch64-linux-gnu`); fixed with `--libdir=lib`. Guest lacked `file`; script now installs `file binutils`.

## glmark2 (T162)

glmark2 22c527cb0556f3a1ac4445aaa52cc532760928d5 (upstream 2023.01-48, GPL-3.0), flavor `null-glesv2`, built in the guest with meson.
Run: `glmark2-es2-null --off-screen -s 1280x720` (default full scene set).
Backend: EGL surfaceless (`EGL_PLATFORM_SURFACELESS_MESA`), off-screen FBO, no display server.
Renderer: Mesa zink over the glibc Turnip ICD (`VK_ICD_FILENAMES`, `MESA_LOADER_DRIVER_OVERRIDE=zink`, `GALLIUM_DRIVER=zink`, `/dev/kgsl-3d0` bound).

```text
=======================================================
    glmark2 2023.01
=======================================================
    OpenGL Information
    GL_VENDOR:      Mesa
    GL_RENDERER:    zink Vulkan 1.4(Turnip Adreno (TM) 740 (MESA_TURNIP))
    GL_VERSION:     OpenGL ES 3.2 Mesa 25.0.7-2+deb13u1
    Surface Config: buf=32 r=8 g=8 b=8 a=8 depth=24 stencil=0 samples=0
    Surface Size:   1280x720 windowed
=======================================================
[build] use-vbo=false: FPS: 186 FrameTime: 5.402 ms
[build] use-vbo=true: FPS: 269 FrameTime: 3.731 ms
[texture] texture-filter=nearest: FPS: 263 FrameTime: 3.806 ms
[texture] texture-filter=linear: FPS: 237 FrameTime: 4.220 ms
[texture] texture-filter=mipmap: FPS: 267 FrameTime: 3.750 ms
[shading] shading=gouraud: FPS: 310 FrameTime: 3.229 ms
[shading] shading=blinn-phong-inf: FPS: 239 FrameTime: 4.191 ms
[shading] shading=phong: FPS: 261 FrameTime: 3.839 ms
[shading] shading=cel: FPS: 266 FrameTime: 3.763 ms
[bump] bump-render=high-poly: FPS: 248 FrameTime: 4.048 ms
[bump] bump-render=normals: FPS: 251 FrameTime: 3.993 ms
[bump] bump-render=height: FPS: 271 FrameTime: 3.702 ms
[effect2d] kernel=0,1,0;1,-4,1;0,1,0;: FPS: 261 FrameTime: 3.837 ms
[effect2d] kernel=1,1,1,1,1;1,1,1,1,1;1,1,1,1,1;: FPS: 215 FrameTime: 4.660 ms
[pulsar] light=false:quads=5:texture=false: FPS: 264 FrameTime: 3.797 ms
[desktop] blur-radius=5:effect=blur:passes=1:separable=true:windows=4: FPS: 202 FrameTime: 4.956 ms
[desktop] effect=shadow:windows=4: FPS: 211 FrameTime: 4.749 ms
[buffer] columns=200:interleave=false:update-dispersion=0.9:update-fraction=0.5:update-method=map: FPS: 172 FrameTime: 5.840 ms
[buffer] columns=200:interleave=false:update-dispersion=0.9:update-fraction=0.5:update-method=subdata: FPS: 156 FrameTime: 6.427 ms
[buffer] columns=200:interleave=true:update-dispersion=0.9:update-fraction=0.5:update-method=map: FPS: 179 FrameTime: 5.595 ms
[ideas] speed=duration: FPS: 156 FrameTime: 6.430 ms
[jellyfish] <default>: FPS: 257 FrameTime: 3.895 ms
[terrain] <default>: FPS: 89 FrameTime: 11.348 ms
[shadow] <default>: FPS: 229 FrameTime: 4.379 ms
[refract] <default>: FPS: 137 FrameTime: 7.314 ms
[conditionals] fragment-steps=0:vertex-steps=0: FPS: 237 FrameTime: 4.227 ms
[conditionals] fragment-steps=5:vertex-steps=0: FPS: 269 FrameTime: 3.726 ms
[conditionals] fragment-steps=0:vertex-steps=5: FPS: 268 FrameTime: 3.744 ms
[function] fragment-complexity=low:fragment-steps=5: FPS: 240 FrameTime: 4.169 ms
[function] fragment-complexity=medium:fragment-steps=5: FPS: 267 FrameTime: 3.759 ms
[loop] fragment-loop=false:fragment-steps=5:vertex-steps=5: FPS: 264 FrameTime: 3.788 ms
[loop] fragment-steps=5:fragment-uniform=false:vertex-steps=5: FPS: 237 FrameTime: 4.228 ms
[loop] fragment-steps=5:fragment-uniform=true:vertex-steps=5: FPS: 268 FrameTime: 3.734 ms
=======================================================
                                  glmark2 Score: 230 
=======================================================
```

## perf diag (T170)

glmark2 `/opt/lodos-glmark2/bin/glmark2-es2-null -s 1280x720 --off-screen` (default full scene set), screen awake (keeper poke every 20 s, no settings changed). Renderer: zink over glibc Turnip (as T162). Script: `scripts/tablet-glmark2-diag.sh`. One run per variant, no repeats (run-to-run noise not measured). Adreno devfreq `cur_freq` and `gpu_load` sampled every 2 s during each run.

| variant | score | max scene fps | terrain fps | cur_freq avg/min/max MHz, gpu_load | rc |
|---|---|---|---|---|---|
| baseline | 230 | 274 | 89 | 222/220/475, 4% | 0 |
| off-screen=8 (`--off-screen=8`) | 227 | 272 | 90 | 220/220/220, 4% | 0 |
| frame-end=finish (`--frame-end=finish`, glFinish per frame) | 271 | 371 | 90 | 220/220/220, 4% | 0 |
| mesa_glthread=true (env) | 228 | 275 | 91 | 220/220/220, 4% | 0 |
| frame-end=none (`--frame-end=none`) | NA | NA (68580 bogus, no sync) | NA | 223/220/719, 1% | 124 (timeout) |
| glthread+frame-end=none | NA | NA | NA | 594/220/719, 52% | 139 (segfault) |

Conclusion:
- The ~4 ms/frame cap is not GPU throughput. In every run that completed, Adreno `cur_freq` stayed at 220 MHz (the minimum) while `gpu_load` was only 4%: the GPU is idle most of the frame and the time goes to the CPU/driver side (zink + Turnip submit + per-frame stalls). Because the GPU never looks busy, the devfreq governor never ramps.
- The ramp does happen when the GPU is busy: in the glthread+frame-end=none run, gpu_load 52% and cur_freq went to 719 MHz. The clock problem is a governor-under-low-load effect, not a fixed cap.
- Per-frame `glFinish` (`--frame-end=finish`) gave the best score, 230 -> 271 (+18%), max 274 -> 371, with the clock still at 220 MHz. Single run; treat as likely but unconfirmed.
- `mesa_glthread=true` and `--off-screen=8` are neutral (228, 227 vs 230).
- Removing sync entirely (`--frame-end=none`) hangs or crashes, so it is not usable as a measurement or a default.
- Screen state: the keeper-paused measurement from the coordinator (230) matches the poked baseline (230), so the screen-awake condition is not what sets the score here.
- Not tested in this run: the app-side `PerformanceHintManager` / sustained-performance path (needs an app build) and the keeper-paused run (touching keeper is outside the agent rules).

Recommended default: no change to `scripts/tablet-guest-zink.sh`. None of the tested env vars helps (glthread is neutral). The only gain is the `--frame-end=finish` glmark2 argument, which is a benchmark setting, not a zink default. Next step for the real fix: keep the GPU busy from the render thread (per-frame GPU work with a sync point) and request a sustained GPU clock from the LodOS app, then re-measure with the same cur_freq logging.







## phoc GPU (T186)

Tablet guest: Debian trixie arm64 proot. phoc (Debian trixie) against the patched wlroots 0.18.2 in `/opt/wlr-lodos` (T165, `LODOS_WLR_NODRM=1`, `WLR_RENDERER=gles2`), Mesa zink over the glibc Turnip ICD (`VK_ICD_FILENAMES` = `/usr/share/vulkan/icd.d/lodos_freedreno_icd.json`, `/dev/kgsl-3d0` bound). Host: headless aarch64 lodos-wl (`--features headless`, `LODOS_WL_NO_DMABUF=1`, 1848x2960, abstract `@lodos-lodos-wl`), frame via SIGUSR1 dump, `docs/screens/T186-tablet-phoc-gpu.png`.

Status: PASS. renderer `zink Vulkan 1.4(Turnip Adreno (TM) 740 (MESA_TURNIP))`; startup (wall from phoc launch): GL renderer 0s, nested toplevel NAs, first non-black GLES SHM readback 0s; frame 1848x2960, luminance stddev 12.52. Image: `docs/screens/T186-tablet-phoc-gpu.png`. Notes: (1) libEGL's surfaceless display has no DRM device on KGSL and falls back to the swrast winsys with GALLIUM_DRIVER=zink; wlroots flags that device as software, so WLR_RENDERER_ALLOW_SOFTWARE=1 is set. The renderer is zink on Turnip (not llvmpipe); the GL renderer string is the evidence. (2) The frame is vertically flipped (same y-flip as T164); not fixed here. (3) phoc's first commits are black until foot paints (~4 s).

## y-flip (T191)

Rebuilt `/opt/wlr-lodos` from the current `patches/wlroots/0001-lodos-nodrm-gles2-shm-readback.patch` (T164 flip fix) via `scripts/tablet-wlroots-build.sh`, now run on every `scripts/tablet-phoc-gpu.sh` call (idempotent by patch sha). Same scene (foot), same settle wait, two renderers:

- pixman (`PHOC_RENDERER=pixman`, `WLR_RENDERER=pixman`): `docs/screens/T191-tablet-pixman.png`, stddev 12.93.
- zink (default, gles2 on zink/Turnip, renderer `zink Vulkan 1.4(Turnip Adreno (TM) 740 (MESA_TURNIP))`): `docs/screens/T191-tablet-zink.png`, stddev 12.93.

Row-mean correlation (pixman vs zink): upright 1.000, flipped -0.053. The zink frame is upright (visually checked: title reads correctly). The T186 y-flip is fixed by the T164 patch on the tablet; the T186 PNG/section is unchanged.













## phosh GPU (T192)

Tablet guest: Debian trixie arm64 proot. phosh 0.46 (trixie) as the phoc `-E` session shell, phoc gles2 against the patched wlroots 0.18.2 in `/opt/wlr-lodos` (`LODOS_WLR_NODRM=1`, `WLR_RENDERER=gles2`), Mesa zink over the glibc Turnip ICD (`VK_ICD_FILENAMES` = `/usr/share/vulkan/icd.d/lodos_freedreno_icd.json`, `/dev/kgsl-3d0` bound). Session dbus on an abstract socket (custom config, guest `/tmp` sockets are not usable by the shell uid). Host: headless aarch64 lodos-wl (`--features headless`, `LODOS_WL_NO_DMABUF=1`, 1848x2960, abstract `@lodos-lodos-wl`), frame via SIGUSR1 dump, `docs/screens/T192-tablet-phosh-gpu.png`.

Status: FAILED (unlock failed (diff 0.0033178765590022386)). phoc log tail (last 60 lines):

```text
(phosh:27862): phosh-vpn-info-DEBUG: 21:25:12.186: Updating vpn icon
(phosh:27862): phosh-vpn-info-DEBUG: 21:25:12.187: Updating vpn status: 0
(phosh:27862): phosh-vpn-info-DEBUG: 21:25:12.187: Updating vpn status
(phosh:27862): phosh-docked-info-DEBUG: 21:25:12.188: Updating docked status
(phosh:27862): phosh-screen-saver-manager-DEBUG: 21:25:12.189: Screensaver marked as inactive
(phosh:27862): phosh-screen-saver-manager-DEBUG: 21:25:12.189: Unarming lock delay timer on power mode change

(phosh:27862): phosh-background-WARNING **: 21:25:12.202: Failed to load background image: Error opening file /usr/share/backgrounds/gnome/adwaita-l.jpg: No such file or directory

(phosh:27862): phosh-background-WARNING **: 21:25:12.203: Failed to load background image: Error opening file /usr/share/backgrounds/gnome/adwaita-l.jpg: No such file or directory
(phosh:27862): phosh-background-DEBUG: 21:25:12.205: Failed to load background image: Operation was cancelled
(phoc:27818): phoc-layer-shell-effects-DEBUG: 21:25:12.207: Alpha Layer surface alpha for 0x5500f29cf0: alpha: 0.824219
(phoc:27818): phoc-layer-surface-DEBUG: 21:25:12.207: layer-surface ack'ed serial 11
(phoc:27818): phoc-layout-transaction-DEBUG: 21:25:12.208: Layout transaction has 2 configures pending
(phoc:27818): phoc-layer-shell-effects-DEBUG: 21:25:12.208: Geometry changed 0,-133 1848x2960
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.208: 0x5500694910: Querying for request mode
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.209: 0x5500694910: Querying for preferred width
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.209: 0x5500694910: Configuration: children = 6/9	columns = 3	spacing = 6
(phoc:27818): phoc-layer-shell-effects-DEBUG: 21:25:12.209: New alpha layer_surface 0x5500f277c0 (res 0x5500f44a60)
(phoc:27818): phoc-layer-shell-effects-DEBUG: 21:25:12.210: New stacked layer_surface 0x5500f37160 (res 0x5500f37040)
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.210: 0x5500694910: Computed child width = 118
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.210: 0x5500694910: Computed preferred width: minimum = 118	natural = 366
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.211: 0x5500694910: Querying preferred height for width = 366
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.211: 0x5500694910: Configuration: children = 6/9	columns = 3	spacing = 6
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.211: 0x5500694910: Computed children values: width = 118	height = 40	cols = 3	rows = 2
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.212: 0x5500694910: Computed preferred height: minimum = 86	natural = 86
(phosh:27862): phosh-home-DEBUG: 21:25:12.218: on_configure_event: 2928x1848, margin: -2913
(phosh:27862): phosh-home-DEBUG: 21:25:12.218: Drag Handle: 15
(phosh:27862): phosh-top-panel-DEBUG: 21:25:12.218: on_configure_event: 2960x1848 margin: -2928
(phosh:27862): phosh-top-panel-DEBUG: 21:25:12.219: Drag Handle: 2778
(phosh:27862): phosh-connectivity-manager-DEBUG: 21:25:12.219: Connectivity changed (0), updating icon to 'network-transmit-receive-symbolic'
(phosh:27862): phosh-shell-DEBUG: 21:25:12.228: Primary monitor 0x55003556e0 scale is 1.000000, mode: 1848x2960, transform is 0
(phosh:27862): phosh-shell-DEBUG: 21:25:12.230: Primary monitor 0x55003556e0 scale is 1.000000, mode: 1848x2960, transform is 0
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.240: 0x5500694910: Querying preferred height for width = 720
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.240: 0x5500694910: Configuration: children = 6/9	columns = 3	spacing = 6
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.240: 0x5500694910: Computed children values: width = 118	height = 40	cols = 3	rows = 2
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.241: 0x5500694910: Computed preferred height: minimum = 86	natural = 86
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.241: 0x5500694910: Doing size allocation
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.242: 0x5500694910: Allocation: x = 546	y = 80	width = 720	height = 86
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.242: 0x5500694910: Before: revealer width = 0	revealer height = 0	child width = 118	child height = 40
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.242: 0x5500694910: cols = 3	rows = 2
(phosh:27862): phosh-quick-settings-box-DEBUG: 21:25:12.242: 0x5500694910: After:  revealer width = 720	revealer height = 0	child width = 236	child height = 40
(phosh:27862): phosh-top-panel-DEBUG: 21:25:12.243: Drag Handle: 1416
(phoc:27818): phoc-layer-shell-effects-DEBUG: 21:25:12.254: Draggable Layer surface margins for 0x5500f06b20: -2913,0
(phoc:27818): phoc-layer-shell-effects-DEBUG: 21:25:12.255: Draggable Layer surface margins for 0x5500ec12c0: -2928,0
(phoc:27818): phoc-layer-shell-effects-DEBUG: 21:25:12.255: Draggable Layer surface drag-mode for 0x5500ec12c0: 1
(phoc:27818): phoc-layer-shell-effects-DEBUG: 21:25:12.255: Draggable Layer surface drag-handle for 0x5500ec12c0: 2778
(phoc:27818): phoc-layer-shell-effects-DEBUG: 21:25:12.256: apply_margin: margin: 0.668533 -211.987975
(phosh:27862): phosh-bt-manager-DEBUG: 21:25:12.270: BT manager initialized
(phosh:27862): phosh-mode-manager-DEBUG: 21:25:12.270: Hostname1 interface initialized
(phosh:27862): phosh-mode-manager-DEBUG: 21:25:12.270: HW flags PHOSH_MODE_HW_POINTER

(phosh:27862): phosh-torch-manager-WARNING **: 21:25:12.271: Failed to get login1 session proxy: Error calling StartServiceByName for org.freedesktop.login1: The permission of the setuid helper is not correct

(phosh:27862): phosh-screen-saver-manager-WARNING **: 21:25:12.272: Failed to get login1 manager proxy: Error calling StartServiceByName for org.freedesktop.login1: The permission of the setuid helper is not correct

(phosh:27862): phosh-suspend-manager-WARNING **: 21:25:12.272: Failed to get login1 manager proxy: Error calling StartServiceByName for org.freedesktop.login1: The permission of the setuid helper is not correct

(phosh:27862): phosh-emergency-calls-manager-WARNING **: 21:25:12.280: Failed to get emergency contacts: GDBus.Error:org.freedesktop.DBus.Error.ServiceUnknown: The name org.gnome.Calls was not provided by any .service files
(phosh:27862): phosh-emergency-calls-manager-DEBUG: 21:25:12.281: Emergency calls disabled in settings
```
