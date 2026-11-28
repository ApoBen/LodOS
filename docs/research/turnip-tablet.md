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
[build] use-vbo=false: FPS: 181 FrameTime: 5.548 ms
[build] use-vbo=true: FPS: 238 FrameTime: 4.215 ms
[texture] texture-filter=nearest: FPS: 222 FrameTime: 4.508 ms
[texture] texture-filter=linear: FPS: 234 FrameTime: 4.278 ms
[texture] texture-filter=mipmap: FPS: 236 FrameTime: 4.244 ms
[shading] shading=gouraud: FPS: 229 FrameTime: 4.379 ms
[shading] shading=blinn-phong-inf: FPS: 226 FrameTime: 4.428 ms
[shading] shading=phong: FPS: 223 FrameTime: 4.492 ms
[shading] shading=cel: FPS: 247 FrameTime: 4.056 ms
[bump] bump-render=high-poly: FPS: 234 FrameTime: 4.283 ms
[bump] bump-render=normals: FPS: 227 FrameTime: 4.406 ms
[bump] bump-render=height: FPS: 225 FrameTime: 4.458 ms
[effect2d] kernel=0,1,0;1,-4,1;0,1,0;: FPS: 229 FrameTime: 4.378 ms
[effect2d] kernel=1,1,1,1,1;1,1,1,1,1;1,1,1,1,1;: FPS: 204 FrameTime: 4.904 ms
[pulsar] light=false:quads=5:texture=false: FPS: 215 FrameTime: 4.666 ms
[desktop] blur-radius=5:effect=blur:passes=1:separable=true:windows=4: FPS: 163 FrameTime: 6.143 ms
[desktop] effect=shadow:windows=4: FPS: 210 FrameTime: 4.771 ms
[buffer] columns=200:interleave=false:update-dispersion=0.9:update-fraction=0.5:update-method=map: FPS: 154 FrameTime: 6.517 ms
[buffer] columns=200:interleave=false:update-dispersion=0.9:update-fraction=0.5:update-method=subdata: FPS: 147 FrameTime: 6.824 ms
[buffer] columns=200:interleave=true:update-dispersion=0.9:update-fraction=0.5:update-method=map: FPS: 180 FrameTime: 5.556 ms
[ideas] speed=duration: FPS: 73 FrameTime: 13.841 ms
[jellyfish] <default>: FPS: 209 FrameTime: 4.797 ms
[terrain] <default>: FPS: 52 FrameTime: 19.379 ms
[shadow] <default>: FPS: 183 FrameTime: 5.490 ms
[refract] <default>: FPS: 130 FrameTime: 7.714 ms
[conditionals] fragment-steps=0:vertex-steps=0: FPS: 226 FrameTime: 4.434 ms
[conditionals] fragment-steps=5:vertex-steps=0: FPS: 227 FrameTime: 4.415 ms
[conditionals] fragment-steps=0:vertex-steps=5: FPS: 229 FrameTime: 4.386 ms
[function] fragment-complexity=low:fragment-steps=5: FPS: 228 FrameTime: 4.390 ms
[function] fragment-complexity=medium:fragment-steps=5: FPS: 230 FrameTime: 4.361 ms
[loop] fragment-loop=false:fragment-steps=5:vertex-steps=5: FPS: 228 FrameTime: 4.387 ms
[loop] fragment-steps=5:fragment-uniform=false:vertex-steps=5: FPS: 224 FrameTime: 4.468 ms
[loop] fragment-steps=5:fragment-uniform=true:vertex-steps=5: FPS: 226 FrameTime: 4.428 ms
=======================================================
                                  glmark2 Score: 201 
=======================================================
```

## wlroots aarch64 (T165)

wlroots 0.18.2 (`cda69b6`, same as PC T090/T096) + `patches/wlroots/0001-lodos-nodrm-gles2-shm-readback.patch`, built natively in the tablet guest (Debian trixie arm64 proot) with `scripts/tablet-wlroots-build.sh`. Options: `-Dbackends=drm,libinput -Dxwayland=enabled -Drenderers=gles2,vulkan`, install prefix `/opt/wlr-lodos`.

- Build time: 92 s (ninja 336/336, guest reports 6 CPUs).
- Exported `wlr_` symbols: 762 (`nm -D --defined-only`).
- Library: `/opt/wlr-lodos/lib/libwlroots-0.18.so` (ARM aarch64); `PATCH_SHA` = patch sha256; `LODOS_WLR_NODRM` present.
- Notes: first run failed only at install-path lookup (meson default libdir is `lib/aarch64-linux-gnu`); fixed with `--libdir=lib`. Guest lacked `file`; script now installs `file binutils`.
