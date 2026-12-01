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

Phone guest: Debian trixie arm64 proot (T171 rootfs, `/data/local/tmp/lodos/panvk`), `/dev/mali0` bound. phosh 0.46 (trixie) as the phoc `-E` session shell; phoc gles2 against the patched wlroots 0.18.2 in `/opt/wlr-lodos` (`scripts/phone-wlroots-build.sh`, patches 0001 + 0002, `LODOS_WLR_NODRM=1`, `WLR_RENDERER=gles2`). Mesa zink over the glibc PanVK ICD (`VK_ICD_FILENAMES` = `/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json`, `GALLIUM_DRIVER=zink`, `EGL_PLATFORM=surfaceless`). Session dbus and system bus on abstract sockets; elogind via the libelogind shim. Host: headless aarch64 lodos-wl (`--features headless`, `LODOS_WL_NO_DMABUF=1`, 1220x2712, abstract `@lodos-lodos-wl`), frame via SIGUSR1 dump, `docs/screens/T202-phone-phosh-gpu.png`. Unlock: guest-only `pam_permit` for phosh (dev unlock, as T192).

Status: FAILED (session exited before a phosh GLES frame). phoc log tail (last 60 lines):

```text
(phoc:30073): phoc-wlroots-DEBUG: 19:25:57.972: [render/egl.c:103]     INVALID (0x00FFFFFFFFFFFFFF): ? texture  ? render
(phoc:30073): phoc-wlroots-DEBUG: 19:25:57.973: [render/egl.c:103]     LINEAR (0x0000000000000000): ? texture  ? render
(phoc:30073): phoc-wlroots-DEBUG: 19:25:57.974: [render/egl.c:169]   VYUY (0x59555956)
(phoc:30073): phoc-wlroots-DEBUG: 19:25:57.975: [render/egl.c:103]     INVALID (0x00FFFFFFFFFFFFFF): ? texture  ? render
(phoc:30073): phoc-wlroots-DEBUG: 19:25:57.976: [render/egl.c:103]     LINEAR (0x0000000000000000): ? texture  ? render
(phoc:30073): phoc-wlroots-DEBUG: 19:25:57.977: [render/egl.c:169]   Y210 (0x30313259)
(phoc:30073): phoc-wlroots-DEBUG: 19:25:57.978: [render/egl.c:103]     INVALID (0x00FFFFFFFFFFFFFF): ? texture  ? render
(phoc:30073): phoc-wlroots-DEBUG: 19:25:57.979: [render/egl.c:103]     LINEAR (0x0000000000000000): ? texture  ? render
(phoc:30073): phoc-wlroots-DEBUG: 19:25:57.980: [render/egl.c:169]   Y212 (0x32313259)
(phoc:30073): phoc-wlroots-DEBUG: 19:25:57.981: [render/egl.c:103]     INVALID (0x00FFFFFFFFFFFFFF): ? texture  ? render
(phoc:30073): phoc-wlroots-DEBUG: 19:25:57.982: [render/egl.c:103]     LINEAR (0x0000000000000000): ? texture  ? render
(phoc:30073): phoc-wlroots-DEBUG: 19:25:57.983: [render/egl.c:169]   Y216 (0x36313259)
(phoc:30073): phoc-wlroots-DEBUG: 19:25:57.984: [render/egl.c:103]     INVALID (0x00FFFFFFFFFFFFFF): ? texture  ? render
(phoc:30073): phoc-wlroots-DEBUG: 19:25:57.984: [render/egl.c:103]     LINEAR (0x0000000000000000): ? texture  ? render
(phoc:30073): phoc-wlroots-DEBUG: 19:25:57.986: [render/egl.c:189] EGL DMA-BUF format modifiers supported
phoc-wlroots-INFO: 19:25:58.008: [render/gles2/renderer.c:577] Creating GLES2 renderer
phoc-wlroots-INFO: 19:25:58.009: [render/gles2/renderer.c:578] Using OpenGL ES 3.2 Mesa 25.0.7-2+deb13u1
phoc-wlroots-INFO: 19:25:58.010: [render/gles2/renderer.c:579] GL vendor: Mesa

(phoc:30073): phoc-wlroots-CRITICAL **: 19:25:58.012: [render/gles2/renderer.c:580] GL renderer: zink Vulkan 1.4(PanVK-G720 MC7 (MESA_PANVK))
phoc-wlroots-INFO: 19:25:58.012: [render/gles2/renderer.c:581] Supported GLES2 extensions: GL_EXT_blend_minmax GL_EXT_multi_draw_arrays GL_EXT_texture_filter_anisotropic GL_EXT_texture_compression_s3tc GL_EXT_texture_compression_dxt1 GL_EXT_texture_compression_rgtc GL_EXT_texture_format_BGRA8888 GL_OES_compressed_ETC1_RGB8_texture GL_OES_depth24 GL_OES_element_index_uint GL_OES_fbo_render_mipmap GL_OES_mapbuffer GL_OES_rgb8_rgba8 GL_OES_standard_derivatives GL_OES_stencil8 GL_OES_texture_3D GL_OES_texture_float GL_OES_texture_float_linear GL_OES_texture_half_float GL_OES_texture_half_float_linear GL_OES_texture_npot GL_OES_vertex_half_float GL_EXT_draw_instanced GL_EXT_texture_sRGB_decode GL_OES_EGL_image GL_OES_depth_texture GL_AMD_performance_monitor GL_OES_packed_depth_stencil GL_EXT_texture_type_2_10_10_10_REV GL_NV_conditional_render GL_OES_get_program_binary GL_APPLE_texture_max_level GL_EXT_discard_framebuffer GL_EXT_read_format_bgra GL_EXT_texture_storage GL_NV_pack_subimage GL_NV_texture_barrier GL_EXT_frag_depth GL_NV_fbo_color_attachments GL_OES_EGL_image_external GL_OES_EGL_sync GL_OES_vertex_array_object GL_OES_viewport_array GL_ANGLE_pack_reverse_row_order GL_ANGLE_texture_compression_dxt3 GL_ANGLE_texture_compression_dxt5 GL_EXT_occlusion_query_boolean GL_EXT_robustness GL_EXT_texture_rg GL_EXT_unpack_subimage GL_NV_draw_buffers GL_NV_read_buffer GL_NV_read_depth GL_NV_read_depth_stencil GL_NV_read_stencil GL_APPLE_sync GL_EXT_draw_buffers GL_EXT_instanced_arrays GL_EXT_map_buffer_range GL_EXT_shadow_samplers GL_KHR_debug GL_KHR_robustness GL_KHR_texture_compression_astc_ldr GL_NV_generate_mipmap_sRGB GL_NV_pixel_buffer_object GL_OES_depth_texture_cube_map GL_OES_required_internalformat GL_OES_surfaceless_context GL_EXT_color_buffer_float GL_EXT_debug_label GL_EXT_sRGB_write_control GL_EXT_separate_shader_objects GL_EXT_shader_group_vote GL_EXT_shader_implicit_conversions GL_EXT_shader_integer_mix GL_EXT_tessellation_point_size GL_EXT_tessellation_shader GL_ANDROID_extension_pack_es31a GL_EXT_base_instance GL_EXT_compressed_ETC1_RGB8_sub_texture GL_EXT_copy_image GL_EXT_draw_buffers_indexed GL_EXT_draw_elements_base_vertex GL_EXT_gpu_shader5 GL_EXT_multi_draw_indirect GL_EXT_polygon_offset_clamp GL_EXT_primitive_bounding_box GL_EXT_render_snorm GL_EXT_shader_io_blocks GL_EXT_texture_border_clamp GL_EXT_texture_buffer GL_EXT_texture_cube_map_array GL_EXT_texture_norm16 GL_EXT_texture_view GL_KHR_blend_equation_advanced GL_KHR_blend_equation_advanced_coherent GL_KHR_context_flush_control GL_KHR_robust_buffer_access_behavior GL_NV_image_formats GL_NV_shader_noperspective_interpolation GL_OES_copy_image GL_OES_draw_buffers_indexed GL_OES_draw_elements_base_vertex GL_OES_gpu_shader5 GL_OES_primitive_bounding_box GL_OES_sample_shading GL_OES_sample_variables GL_OES_shader_io_blocks GL_OES_shader_multisample_interpolation GL_OES_tessellation_point_size GL_OES_tessellation_shader GL_OES_texture_border_clamp GL_OES_texture_buffer GL_OES_texture_cube_map_array GL_OES_texture_stencil8 GL_OES_texture_storage_multisample_2d_array GL_OES_texture_view GL_EXT_blend_func_extended GL_EXT_buffer_storage GL_EXT_float_blend GL_EXT_geometry_point_size GL_EXT_geometry_shader GL_EXT_texture_sRGB_R8 GL_EXT_texture_sRGB_RG8 GL_KHR_no_error GL_KHR_texture_compression_astc_sliced_3d GL_OES_EGL_image_external_essl3 GL_OES_geometry_point_size GL_OES_geometry_shader GL_OES_shader_image_atomic GL_EXT_clear_texture GL_EXT_clip_cull_distance GL_EXT_conservative_depth GL_EXT_disjoint_timer_query GL_EXT_multisampled_render_to_texture GL_EXT_multisampled_render_to_texture2 GL_EXT_texture_compression_s3tc_srgb GL_MESA_shader_integer_functions GL_EXT_clip_control GL_EXT_color_buffer_half_float GL_EXT_memory_object GL_EXT_memory_object_fd GL_EXT_semaphore GL_EXT_semaphore_fd GL_EXT_texture_compression_bptc GL_EXT_texture_mirror_clamp_to_edge GL_KHR_parallel_shader_compile GL_EXT_EGL_image_storage GL_MESA_framebuffer_flip_y GL_OVR_multiview GL_OVR_multiview2 GL_OVR_multiview_multisampled_render_to_texture GL_EXT_demote_to_helper_invocation GL_EXT_depth_clamp GL_EXT_texture_query_lod GL_MESA_sampler_objects GL_EXT_EGL_image_storage_compression GL_EXT_texture_storage_compression GL_MESA_bgra 
(phoc:30073): phoc-wlroots-DEBUG: 19:25:58.015: [render/gles2/renderer.c:638] GPU reset notifications are enabled
(phoc:30073): phoc-wlroots-DEBUG: 19:25:58.089: [render/egl.c:986] EGL device has no render node
(phoc:30073): phoc-wlroots-DEBUG: 19:25:58.090: [render/allocator/allocator.c:122] Trying to create shm allocator
(phoc:30073): phoc-wlroots-DEBUG: 19:25:58.091: [render/allocator/shm.c:118] Created shm allocator
(phoc:30073): phoc-wlroots-DEBUG: 19:25:58.093: [render/egl.c:986] EGL device has no render node

(phoc:30073): phoc-wlroots-CRITICAL **: 19:25:58.094: [types/wlr_drm.c:206] Failed to get DRM FD from renderer
(phoc:30073): GLib-GIO-DEBUG: 19:25:58.153: _g_io_module_get_default: Found default implementation memory (GMemorySettingsBackend) for ?gsettings-backend?
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.155: New keybinding close for <Alt>F4
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.155: New keybinding cycle-windows for <Alt>Escape
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.156: New keybinding cycle-windows-backward for <Shift><Alt>Escape
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.157: New keybinding maximize for <Super>Up
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.158: New keybinding toggle-maximized for <Alt>F10
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.159: New keybinding move-to-monitor-up for <Super><Shift>Up
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.160: New keybinding move-to-monitor-down for <Super><Shift>Down
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.160: New keybinding move-to-monitor-right for <Super><Shift>Right
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.161: New keybinding move-to-monitor-left for <Super><Shift>Left
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.163: New keybinding switch-applications for <Super>Tab
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.164: New keybinding switch-applications for <Alt>Tab
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.165: New keybinding switch-applications-backward for <Shift><Super>Tab
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.165: New keybinding switch-applications-backward for <Shift><Alt>Tab
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.166: New keybinding unmaximize for <Super>Down
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.167: New keybinding unmaximize for <Alt>F5
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.167: New keybinding switch-input-source for <Super>space
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.168: New keybinding switch-input-source for XF86Keyboard
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.169: New keybinding toggle-tiled-left for <Super>Left
(phoc:30073): phoc-keybindings-DEBUG: 19:25:58.171: New keybinding toggle-tiled-right for <Super>Right
(phoc:30073): phoc-settings-DEBUG: 19:25:58.172: Parsed mode 1220x2712@0.000000 for output WL-1
(phoc:30073): GLib-DEBUG: 19:25:58.173: setenv()/putenv() are not thread-safe and should not be used after threads are created
phoc-idle-inhibit-INFO: 19:25:58.174: Initializing idle inhibit interface
phoc-gtk-shell-INFO: 19:25:58.177: Initializing gtk-shell interface
phoc-phosh-private-INFO: 19:25:58.178: Initializing phosh private interface
(phoc:30073): phoc-desktop-DEBUG: 19:25:58.179: auto-maximize: 1
(phoc:30073): phoc-input-DEBUG: 19:25:58.180: Initializing phoc input
(phoc:30073): phoc-cursor-DEBUG: 19:25:58.183: Setting cursor theme to Adwaita, size: 24
phoc-wlroots-INFO: 19:25:58.185: [wayland] bind() failed with error: Address already in use

(phoc:30073): phoc-server-WARNING **: 19:25:58.187: Unable to open wayland socket: No such file or directory
Segmentation fault
```
