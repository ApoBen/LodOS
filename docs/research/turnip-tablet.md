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
