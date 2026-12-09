# lodos-wl

Minimal Wayland host server (S2: Android SurfaceView + PC headless backend).

## What

- Implements Wayland protocols: `wl_compositor`, `wl_shm` (ARGB8888, XRGB8888, ABGR8888, XBGR8888), `xdg_wm_base`, `wl_seat`, `wl_output` + `zxdg_output_manager_v1`, `wp_viewporter`, `zwp_relative_pointer_manager_v1`, `zwp_pointer_constraints_v1`, `wp_presentation`
- Android backend: copies Wayland SHM buffers to `ANativeWindow` via JNI
- Headless backend (`feature=headless`): composites to in-memory RGBA8888 `Framebuffer`, PPM dump hook (`LODOS_WL_DUMP` on `SIGUSR1` or after N frames), synthetic input injection for automated testing

## Why

S2 system component: Android SurfaceView + PC headless Wayland host (nested compositor backend).

## Build

Default: Android library (cdylib + rlib). Build with cargo ndk:

```bash
cargo ndk -t arm64-v8a -P 29 build --release
```

PC headless: `cargo build --release --features headless`

## Test

Rust tests in `lib.rs`. Headless integration tests require `wayland-client` and `wayland-protocols`.

## Used by

- `scripts/phone-gpu-safety.sh`: builds and installs to `JNI/liblodos_wl_bin.so`
- `scripts/phone-display-test.sh`: tests lodos-wl
- `scripts/pc-desktop.sh`: headless host for phoc nested with wlroots wayland backend
