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
