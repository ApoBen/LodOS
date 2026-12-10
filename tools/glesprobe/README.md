# glesprobe

## What

A small host-side C probe (`glesprobe.c`) that creates a surfaceless Mesa EGL
context (EGL_EXT_platform_surfaceless + a 64x64 pbuffer), binds OpenGL ES 2,
and exercises GLES2 texture-upload/draw paths. It prints:

- `RENDERER <string>` and `EXT <bgra> <unpack_subimage>` (whether
  GL_EXT_texture_format_BGRA8888 / GL_EXT_unpack_subimage are present),
- one `CASE ...` line per test case (rgba_linear, rgba_mipdefault, bgra_linear,
  bgra_rowlength, bgra_subimage, rgbx_shader, solid_shader): center pixel RGBX
  read back via glReadPixels plus the GL error code,
- with `--bench [frames]` (default 600): a `BENCH frames=.. ms=.. fps=.. mpix_s=..`
  line for a 1280x720 RGBA8 FBO, 8 blended fullscreen textured quads per frame,
  glFinish every 60 frames.

A prebuilt x86_64 binary is checked in as `glesprobe`.

## Why

To check what GL renderer (including Mesa zink on top of the Turnip/PanVK/Vk-ICD
Vulkan stacks) actually delivers for the texture paths LodOS cares about —
BGRA8888 uploads, GL_UNPACK_ROW_LENGTH, subimage uploads — without a display,
and to get a comparable fps/mpix_s number. Background: docs/research/T097-zink-texture.md.

## Build

```sh
sh tools/glesprobe/build.sh
```

No arguments; compiles with `cc -O2 -Wall -Wextra -lEGL -lGLESv2` into
`./glesprobe` in this directory. Needs libEGL/libGLESv2 development files on the host.
Caller scripts instead copy `glesprobe.c` into the guest and compile it there.

## Test

Run `./glesprobe` (or `./glesprobe --bench 600`) directly. Existing callers wrap it:

- scripts/tablet-guest-zink.sh — runs it in the tablet Debian guest over zink/Turnip.
- scripts/phone-guest-panvk.sh — runs it in the phone proot guest over zink/PanVK (needs the phone).
- scripts/phone-phosh-gpu.sh — uses it to read the GL renderer string in the phosh session (needs the phone).
- scripts/pc-glesprobe-guest.sh — compiles and runs it on PC for T139 (guest zink + host ICD bridge).

Accept scripts that check its output include orch/accept/T139.sh, orch/accept/T142.sh,
orch/accept/T569.sh. A known-issues page is docs/TROUBLESHOOTING.md.

## Used by

The scripts and accept scripts listed under Test; results are recorded in
docs/PARITY.md and docs/research/panvk-kbase.md. No android/app code references it.