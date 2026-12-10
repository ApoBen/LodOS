# turnipprobe

Vulkan ICD probing tool for validating Turnip (Adreno) driver functionality.

## What

Probes Vulkan ICD libraries (libvulkan.so) by:

- Testing Vulkan 1.1 instance/device creation with the custom ICD
- Enumerating physical devices and querying properties: device name, API version, driver version, vendor ID
- Executing a compute pipeline with a test shader (fills 4KiB buffer with odd numbers: 2*i+1)
- Validating device memory requirements (checks for host-visible coherent memory)

Returns success/failure based on Vulkan API calls.

## Why

Used in `scripts/tablet-guest-turnip.sh` to validate Turnip (Adreno) Vulkan ICD in Debian arm64 proot environment. Confirms the custom libvulkan_freedreno.so ICD supports compute pipelines and exposes correct device properties.

## Build

Build script: `tools/turnipprobe/build.sh`

- Compiles `fill.comp` (compute shader) to SPIR-V using glslc
- Converts SPIR-V to C header `fill_spv.h` with embedded byte array
- Compiles `turnipprobe.c` to binary with Android NDK clang (target: aarch64-linux-android31)
- Output: `tools/turnipprobe/turnipprobe`

Requires: Android NDK clang, glslc, Vulkan 1.1 SDK. Source: `tools/turnipprobe/build.sh`.

## Test

Basic probe (device info only):

```bash
./turnipprobe /path/to/libvulkan.so
```

Expected output: `DEVICE_OK` followed by device properties

Compute probe (shader execution):

```bash
VK_ICD_FILENAMES=/path/to/icd.json ./turnipprobe /path/to/libvulkan.so --compute
```

Expected output: `COMPUTE_OK sum=<sum>` where sum should equal 1048576

Both require Vulkan 1.1 support.

## Used by

- `scripts/tablet-guest-turnip.sh`: Deploys turnipprobe to tablet's Debian proot rootfs, compiles it there, runs both modes to validate Turnip ICD compute pipeline support.
