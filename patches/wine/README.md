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

In `map_file_into_view()`, when `mmap()` of the file fails with EACCES and VPROT_EXEC is requested, use `anon_mmap_fixed()`
and copy the section data in.

**No record that it was ever built or run (checked 2026-12-22). Two known mistakes, do not use it as it is:**
- The environment check is inverted: `!getenv( "LODOS_WINE_ANON_IMAGE" )`. Setting the variable switches the fallback OFF, and
  the log message says the opposite.
- It looks in the wrong place. Wine maps the file without PROT_EXEC, which Android allows. Android refuses the later
  `mprotect()` to executable, and only for pages that were written.

## Test

Apply patch, build Wine, run existing Wine tests. Verify that executables that previously failed to load now work on execmod-enabled devices.

## Upstreamable

No. This is Android-specific workaround for execmod. Android kernel config can be patched to disable execmod or enable PIE/PPA, which would make this patch unnecessary.
