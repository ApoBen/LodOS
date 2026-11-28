# T097 zink GLES2 texture-format probe

Probe: `tools/glesprobe/glesprobe`, surfaceless EGL, GLES2, 64x64 RGBA texture FBO. The requested zink run was not available in this environment: setting `MESA_LOADER_DRIVER_OVERRIDE=zink` still selected llvmpipe. Local output:

```text
RENDERER llvmpipe (LLVM 23.1.4, 256 bits)
EXT 1 1
CASE rgba_linear center=255,0,0,255 glerr=0x0000
CASE rgba_mipdefault center=0,0,0,255 glerr=0x0000
CASE bgra_linear center=255,0,0,255 glerr=0x0000
CASE bgra_rowlength center=255,0,0,255 glerr=0x0000
CASE bgra_subimage center=255,0,0,255 glerr=0x0000
CASE rgbx_shader center=255,0,0,255 glerr=0x0000
```

The BGRA upload, row-length, subimage, and RGBX shader cases work on llvmpipe; only the deliberately mip-incomplete default-filter control is black. This does not establish zink behavior; the acceptance run on Arc must supply that evidence.

Conclusion: No zink bug is demonstrated locally; if Arc's zink probe renders all BGRA cases red, the failure is in wlroots' GL state or draw path. Suggested wlroots patch: explicitly set `GL_TEXTURE_MIN_FILTER` and `GL_TEXTURE_MAG_FILTER` to `GL_LINEAR` on every shm texture creation/update path, then verify the active texture unit and sampler binding before drawing.
