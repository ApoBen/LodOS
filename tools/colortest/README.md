# tools/colortest

## What
Known-colour Windows test exe (single C source, `colortest.c`). It clears a 1280x720
DXGI swapchain (R8G8B8A8) to pure red, holds it 9 s, then ResizeBuffers to
1024x576 with format change B8G8R8A8 and holds red again (9 s). Left half of the
frame is an attachment clear, right half a pixel-shader red draw. It forces Wine
DllOverrides d3d11/dxgi=native (DXVK path). Progress is signalled via marker files
in the working directory (cwd = files/colortest on device): `phase1`, `phase2`,
`done`, `err_resize`, and `adapter` (DXGI adapter name).

## Why
Games draw, not clear, and colour bugs hide in format-swap paths. A known pure-red
test through the real GameActivity/DXVK present path proves the pipeline is correct
before trusting game output. Used to diagnose the R/B swap after ResizeBuffers
(documented in docs/compat.md, COLORS_OK baseline).

## Build
`bash tools/colortest/build.sh` -> `build/colortest/colortest.exe`
(mingw-w64 x86_64 static; needs /usr/bin/x86_64-w64-mingw32-gcc). No args.
Called first by scripts/phone-colortest.sh before each run.

## Test
`bash scripts/phone-colortest.sh` (needs phone + GPU): builds the exe, pushes it to
org.lodos.app files/colortest, launches it via GameActivity (dxvkVersion
2.6.1-gplasync), waits for phase markers, samples screen colours, prints
`COLORTEST phase1=R,G,B phase2=R,G,B COLORS_OK=<0|1>` (OK = both centre pixels
red-dominant: R>200, G<60, B<60). Not runnable on a sandbox without a phone/GPU.

## Used by
- scripts/phone-colortest.sh: the runner above (T469).
- scripts/phone-steam-load-test.sh: runs phone-colortest.sh once per load test for
  its COLORS_OK metric.
- docs/compat.md: documents the R/B swap finding and the baseline.
- android/app/src/main/java/org/lodos/app/GameActivity.kt: reads optional extra env
  from `colortest/env` (filesDir) when set (debug hook, TMPDEBUG line).
- orch/accept/T569.sh: includes tools/colortest/build.sh in the build-script shellcheck list.