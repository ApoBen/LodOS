# T171: PanVK on Mali (/dev/mali0) in the phone glibc guest

Status: GPU works via PanVK + zink in the proot Debian arm64 guest. Acceptance script
`orch/accept/T171.sh` still exits 1 on its vulkaninfo check (see "Acceptance").

## Setup
- Driver build: `build/panvk-jim-glibc` (T184, MIT JimVulkan, G720/CSF). Chosen by
  `scripts/phone-guest-panvk.sh` because it exists (jim first, per review70).
  `build/panvk-kbase-glibc` (T181, zenithblue kbase) was not run.
- Guest: proot Debian trixie arm64, `/dev/mali0` bound (`-b /dev/mali0`).
- ICD: `VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json`, no other ICD.
- GL: `MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink EGL_PLATFORM=surfaceless`.
- Phone: POCO X7 Pro (Mali-G720 / Immortalis class), not rooted.

## Results (run 2026-11-28, phone)
- `/dev/mali0` open from guest: `MALI0_OPEN_OK` (no SELinux denial).
- `vulkaninfo --summary`: GPU0 `deviceName = PanVK-G720 MC7`, `driverName = panvk`,
  `driverID = DRIVER_ID_MESA_PANVK`, `vendorID = 0x13b5` (ARM), `deviceID = 0xc8700010`,
  `PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU`, Mesa 27.0.0-devel (git-58f2c55854).
- glesprobe: `RENDERER zink Vulkan 1.4(PanVK-G720 MC7 (MESA_PANVK))`.
  All 7 CASE lines `glerr=0x0000`, centre pixels as expected.
- `BENCH frames=600 ms=505.5 fps=1187.0 mpix_s=8751` (run 1);
  `BENCH frames=600 ms=609.1 fps=985.0 mpix_s=7262` (run 2). Numbers vary between runs.
- Warning printed by PanVK: "not a conformant Vulkan implementation, testing use only."

## Acceptance
`orch/accept/T171.sh` greps `deviceName *= *.*(mali|immortalis)`. The real name is
`PanVK-G720 MC7`, which contains neither `mali` nor `immortalis`, so the check fails
even though the device is the G720. Not fixed here: orch/*.sh is not runner-editable.
Decision for coordinator: relax the grep to `panvk|g720` (or accept `PanVK-G720`).

## Notes
- No software fallback was used; llvmpipe/lavapipe/softpipe/swiftshader absent.
- No upstream code was modified in this task; no new patch files.
- Vulkan driver is MIT (JimVulkan/Mesa); the kbase fork license is still an open question
  for the kbase build only.

## packaging (T205)

Script: `scripts/package-gpu-driver.sh [SRC_DIR]` (default `build/panvk-jim-glibc`).
Output: `build/dist/panvk-g7xx-<shortsha>.tar.gz` where shortsha = first 12 hex of sha256(libvulkan_panfrost.so).

Tarball layout:
- `panvk/libvulkan_panfrost.so` — the Vulkan ICD driver (aarch64, ~23 MB)
- `panvk/panfrost_icd.aarch64.json` — ICD manifest with relative `library_path` (`./libvulkan_panfrost.so`)
- `panvk/manifest.json` — machine-readable metadata: name, lib_sha256, lib_size, source_repo, source_commit, license, arch
- `panvk/LICENSES/` — LICENSE (repo top-level MIT) and MIT.txt (SPDX MIT text from Mesa LICENSES/)

Determinism: `tar --sort=name --owner=0 --group=0 --mtime=@0 | gzip -n`. Byte-identical on rerun.
Source: JimVulkan/mali-panvk @ 58f2c55 (MIT). Commit read from `third_party/src/mali-panvk/.git` if present.

## driver index (T208)

Script: `scripts/make-driver-index.py [DIST_DIR] [--base-url URL]` (Python 3 stdlib only).
Default `DIST_DIR` = `build/dist`; default `--base-url` = `https://github.com/ApoBen/LodOS/releases/download/drivers`.
Output: `DIST_DIR/drivers-index.json` (overwritten each run; do not commit `build/dist`).

Usage:
```
scripts/package-gpu-driver.sh
scripts/make-driver-index.py            # -> build/dist/drivers-index.json
```

Format (`json.dump(sort_keys=True, indent=1)`, no timestamps, deterministic):
```
{"schema": 1, "drivers": [{"file", "url", "sha256", "size", "name", "lib_sha256",
  "source_repo", "source_commit", "license", "arch"}, ...]}
```

## phosh GPU (T202)

Status: **TODO** - need to run scripts/phone-phosh-gpu.sh and verify renderer is zink over PanVK.

Setup:
- Phone guest: Debian trixie arm64 proot (same as T171).
- wlroots: patched with 0001-lodos-nodrm-gles2-shm-readback.patch and 0002-revert-layer-shell-0-dimension-anchor-check.patch (same as T191).
- phosh 0.46 (trixie) running as phoc `-E` session shell.
- GL renderer: zink over PanVK ICD (`GALLIUM_DRIVER=zink VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json EGL_PLATFORM=surfaceless`).
- No DRM device (surfaceless EGL), so `grim` may not work; manual screenshot required.
- Output: `docs/screens/T202-phone-phosh-gpu.png` (PNG_STDDEV > 5 required).

Script: `scripts/phone-phosh-gpu.sh` (PHONE only, uses ANDROID_SERIAL).
- Checks: PHOC_GL_RENDERER (zink on PanVK-G720 MC7), PHOSH_ALIVE=1, PNG exists.
- Requires: PanVK driver at `/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json` (T171).
- Rebuilds wlroots if `/opt/wlr-lodos/lib/libwlroots-0.18.so` missing (phone-wlroots-build.sh).
- Phosh PAM: pam_permit (dev unlock) to avoid passcode requirement.
- No software fallback (D22): fails if renderer is llvmpipe/softpipe/lavapipe/swrast/swiftshader.
