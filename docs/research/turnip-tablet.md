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

Tablet guest: Debian trixie arm64 proot. phosh 0.46 (trixie) as the phoc `-E` session shell, phoc gles2 against the patched wlroots 0.18.2 in `/opt/wlr-lodos` (`LODOS_WLR_NODRM=1`, `WLR_RENDERER=gles2`), Mesa zink over the glibc Turnip ICD (`VK_ICD_FILENAMES` = `/usr/share/vulkan/icd.d/lodos_freedreno_icd.json`, `/dev/kgsl-3d0` bound). Session dbus on an abstract socket (custom config, guest `/tmp` sockets are not usable by the shell uid). Host: headless aarch64 lodos-wl (`--features headless`, `LODOS_WL_NO_DMABUF=1`, 720x1600, abstract `@lodos-lodos-wl`), frame via SIGUSR1 dump, `docs/screens/T192-tablet-phosh-gpu.png`.

Status: FAILED (phosh not running at dump time). phoc log tail (last 60 lines):

```text
(phosh:12497): Gdk-DEBUG: 19:38:43.933: zwlr_layer_surface_v1#81: error 1: height 0 requested without setting top and bottom anchors

(phoc:12456): phoc-surface-DEBUG: 19:38:43.935: Surface 0x5500f00630 destroyed
(phosh:12497): phosh-layer-surface-DEBUG: 19:38:43.935: Trying to stack an unmapped layer surface 'phosh background'

(phosh:12497): phosh-drag-surface-CRITICAL **: 19:38:43.937: on_phosh_drag_surface_mapped: assertion 'priv->drag_surface' failed
(phoc:12456): phoc-surface-DEBUG: 19:38:43.939: Surface 0x5500f673b0 destroyed
(phoc:12456): phoc-wlroots-DEBUG: 19:38:43.941: [types/output/cursor.c:410] Falling back to software cursor on output 'WL-1'
(phosh:12497): phosh-layer-surface-DEBUG: 19:38:43.945: Mapped 'phosh background' (0x55003f21f0)
(phoc:12456): phoc-layer-shell-effects-DEBUG: 19:38:43.947: Destroying layer_shell_effects 0x5500ebc980 (res 0x5500f32c30)
(phosh:12497): phosh-app-grid-DEBUG: 19:38:43.948: Filter-adaptive: 1
(phoc:12456): phoc-phosh-private-DEBUG: 19:38:43.949: Destroying phosh 0x5500ed3780 (res 0x5500f328d0)
(phosh:12497): phosh-home-DEBUG: 19:38:43.950: Setting state to PHOSH_HOME_STATE_UNFOLDED
(phosh:12497): phosh-home-DEBUG: 19:38:43.952: Drag Handle: 15
(phoc:12456): phoc-device-state-DEBUG: 19:38:43.952: Destroying device_state 0x5500ece660 (res 0x5500f30560)
(phoc:12456): phoc-phosh-private-DEBUG: 19:38:43.954: Destroying private_keyboard_event 0x5500fc6c50 (res 0x5500f34d50)
(phosh:12497): phosh-keyboard-events-DEBUG: 19:38:43.955: Grabbing accelerator XF86PowerOff
(phoc:12456): phoc-cursor-DEBUG: 19:38:43.956: entered surface 0x5500f67e00, lx: 100.000000, ly: 100.000000, sx: 100.000000, sy: 100.000000
(phoc:12456): phoc-seat-DEBUG: 19:38:43.957: Trying to focus view (nil)
(phoc:12456): phoc-surface-DEBUG: 19:38:43.959: Surface 0x5500f67780 destroyed
(phoc:12456): phoc-layer-shell-effects-DEBUG: 19:38:43.963: Destroying alpha_layer_surface 0x5500f26880 (res 0x5500f35530)
(phoc:12456): phoc-layer-shell-effects-DEBUG: 19:38:43.966: Destroying stacked_layer_surface 0x5500f35410 (res 0x5500f352f0)
(phoc:12456): phoc-output-DEBUG: 19:38:43.967: Stacking 'phosh top-panel background' below 'phosh top-panel'
(phoc:12456): phoc-wlroots-DEBUG: 19:38:43.968: [types/output/cursor.c:410] Falling back to software cursor on output 'WL-1'
(phoc:12456): phoc-cursor-DEBUG: 19:38:43.970: entered surface (nil), lx: 100.000000, ly: 100.000000, sx: 0.000000, sy: 0.000000
(phoc:12456): phoc-surface-DEBUG: 19:38:43.971: Surface 0x5500f67e00 destroyed
(phoc:12456): phoc-layer-shell-effects-DEBUG: 19:38:43.974: Destroying alpha_layer_surface 0x5500f26990 (res 0x5500f362b0)
(phoc:12456): phoc-layer-shell-effects-DEBUG: 19:38:43.974: Destroying stacked_layer_surface 0x5500f363d0 (res 0x5500f36190)
(phoc:12456): phoc-layer-shell-effects-DEBUG: 19:38:43.976: Destroying stacked_layer_surface 0x5500f3c100 (res 0x5500f3bfe0)
(phosh:12497): phosh-proximity-DEBUG: 19:38:43.976: Found no proximity sensor
(phoc:12456): phoc-surface-DEBUG: 19:38:43.977: Surface 0x5500feffe0 destroyed
(phosh:12497): phosh-ambient-DEBUG: 19:38:43.977: Found no ambient sensor
(phoc:12456): phoc-layer-shell-effects-DEBUG: 19:38:43.978: Destroying draggable_layer_surface 0x5500efe8e0 (res 0x5500f3c340)
(phoc:12456): phoc-phosh-private-DEBUG: 19:38:43.978: Destroying startup_tracker 0x5500f695d0 (res 0x5500f37ff0)
(phoc:12456): phoc-surface-DEBUG: 19:38:43.979: Surface 0x5500fecae0 destroyed
(phoc:12456): phoc-surface-DEBUG: 19:38:43.980: Surface 0x5500fecef0 destroyed
(phoc:12456): phoc-layer-shell-effects-DEBUG: 19:38:43.980: Destroying alpha_layer_surface 0x5500f26110 (res 0x5500f3c220)
(phoc:12456): phoc-layer-shell-effects-DEBUG: 19:38:43.981: Destroying alpha_layer_surface 0x5500f26220 (res 0x5500f32d50)
(phoc:12456): phoc-layer-shell-effects-DEBUG: 19:38:43.983: Destroying stacked_layer_surface 0x5500f3cb20 (res 0x5500f3ca00)
(phoc:12456): phoc-surface-DEBUG: 19:38:43.984: Surface 0x5500ff0630 destroyed
(phosh:12497): GLib-GIO-DEBUG: 19:38:43.984: mnt_monitor_get_fd failed: Operation not permitted
(phosh:12497): phosh-mount-manager-DEBUG: 19:38:43.994: Session active: 0
(phosh:12497): GLib-DEBUG: 19:38:44.001: unsetenv() is not thread-safe and should not be used after threads are created
(phosh:12497): phosh-gnome-shell-manager-DEBUG: 19:38:44.002: Creating gnome shell DBus manager
(phosh:12497): phosh-gnome-shell-manager-DEBUG: 19:38:44.005: Key repeat enabled (delay: 500, interval: 30)
(phosh:12497): phosh-keyboard-events-DEBUG: 19:38:44.007: Grabbing accelerator <Shift>Print
(phosh:12497): phosh-keyboard-events-DEBUG: 19:38:44.011: Grabbing accelerator <Alt>F2
(phosh:12497): phosh-network-auth-manager-DEBUG: 19:38:44.014: Network-auth-manager initialized
phoc-wlroots-INFO: 19:38:44.018: [render/gles2/pass.c:112] LODOS_NODRM shm commit frame=4 size=720x1600 sample_rgb_sum=0 nonblack=0/4096
(phosh:12497): phosh-emergency-calls-manager-DEBUG: 19:38:44.019: Emergency calls disabled in settings
phosh-emergency-calls-manager-Message: 19:38:44.021: Disabling emergency calls
(phosh:12497): phosh-shell-DEBUG: 19:38:44.024: Primary monitor 0x550026cde0 scale is 1.000000, mode: 720x1600, transform is 0
phosh-main-Message: 19:38:44.025: Phosh ready after 1.78s
Gdk-Message: 19:38:44.028: Error 71 (Protocol error) dispatching to Wayland display.
(phoc:12456): phoc-input-device-DEBUG: 19:38:44.047: Device destroy 0x5500f974a0
(phoc:12456): phoc-seat-DEBUG: 19:38:44.048: Removing pointer device: wayland-pointer-seat0
(phoc:12456): phoc-input-device-DEBUG: 19:38:44.050: Device destroy 0x5500efaa40
(phoc:12456): phoc-seat-DEBUG: 19:38:44.051: Removing touch device: wayland-touch-seat0
(phoc:12456): phoc-input-device-DEBUG: 19:38:44.052: Device destroy 0x5500ecf050
(phoc:12456): GLib-DEBUG: 19:38:44.095: unsetenv() is not thread-safe and should not be used after threads are created
```
