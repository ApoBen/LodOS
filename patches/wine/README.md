# Wine patches for LodOS

- Upstream: https://github.com/AndreRH/hangover (Wine `arm64ec` submodule commit `3ea3a14941b6a122b892c84141ce9662c008081e`)
- Pinned commit: `56e385b7ff490edd281b288f420677093563560b`
- License: LGPL-2.1-or-later

This directory contains Wine patches specific to Android execution
with execmod restrictions.

## 0001-android-anon-copy-image-sections.patch

## What

Anonymous RWX fallback for executable sections when file-backed PROT_EXEC mmaps fail with EACCES on Android with execmod.

## Why

On Android with execmod (no PIE/PPA), file-backed PROT_EXEC mmaps fail with EACCES, breaking Wine's normal loading path. This patch falls back to anonymous memory and copies the section data in, then applies relocations and final protections.

## How

In `map_file_into_view()`, detect EACCES when VPROT_EXEC is requested. If `LODOS_WINE_ANON_IMAGE=1` is set, use `anon_mmap_fixed()` with PROT_READ|PROT_WRITE|PROT_EXEC, copy section data from file, and return success. Without the env gate, Wine logs a warning but continues with the normal read() fallback.

## Test

Apply patch, build Wine, run existing Wine tests. Verify that executables that previously failed to load now work on execmod-enabled devices.

## Upstreamable

No. This is Android-specific workaround for execmod. Android kernel config can be patched to disable execmod or enable PIE/PPA, which would make this patch unnecessary.
