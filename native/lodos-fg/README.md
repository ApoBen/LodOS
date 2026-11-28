# LodOS Vulkan frame generation and scaling layer

`lodos-fg` is a Vulkan instance layer for Linux desktop applications. It scales the app-facing swapchain extent and uses the FSR1 EASU+RCAS compute path for supported formats. The repository also contains the standalone FSR1 compute API and its offscreen example.

## Build

Requirements: CMake 3.18+, a C11 compiler, Vulkan headers and loader development files, libpng development files, `glslangValidator`, and Python 3. Configure and build from the repository root:

```sh
cmake -S native/lodos-fg -B build/lodos-fg -DCMAKE_BUILD_TYPE=Release
cmake --build build/lodos-fg
```

This builds `liblodos_fg.so`, the standalone compute library, and test/example executables. The generated build-tree manifest `build/lodos-fg/lodos_fg.json` keeps its relative library path for development and tests.

## Install

For the default prefix (`/usr/local`), install with:

```sh
cmake --install build/lodos-fg
```

The layer is installed to `lib/liblodos_fg.so` (or the platform's configured library directory), with its explicit layer manifest in `share/vulkan/explicit_layer.d/lodos_fg.json`. The installed manifest embeds the absolute library path configured at CMake configure time. To install into a non-default prefix, configure with that prefix so the manifest matches it:

```sh
cmake -S native/lodos-fg -B build/lodos-fg -DCMAKE_INSTALL_PREFIX="$HOME/.local"
cmake --build build/lodos-fg
cmake --install build/lodos-fg
```

## Usage

Enable the installed layer for one Vulkan application with the loader environment variables. For example, with `vkcube` from the Vulkan tools package:

```sh
LODOS_FG=1 VK_INSTANCE_LAYERS=VK_LAYER_LODOS_fg vkcube
```

The Vulkan loader discovers the installed manifest in its standard data directory. To try a build without installing, point `VK_LAYER_PATH` at the build directory:

```sh
LODOS_FG=1 VK_LAYER_PATH="$PWD/build/lodos-fg" \
  VK_INSTANCE_LAYERS=VK_LAYER_LODOS_fg vkcube
```

The layer is disabled unless `LODOS_FG=1` (also accepts `true` or `yes`). By default it uses the balanced 1.7x scale preset; choose `quality` (1.5x), `balanced` (1.7x), or `performance` (2x) with `LODOS_FG_PRESET`. When the surface leaves its extent undefined, the layer uses `LODOS_FG_OUTPUT` if set, otherwise a 1280x720 target. `LODOS_FG_MODE=blit` selects the linear-blit comparison path; supported 8-bit RGBA/BGRA formats otherwise use FSR1. Frame generation modes 1 and 2 currently duplicate frames; mode 3 is planned.

## Environment variables

| Variable | Meaning |
|---|---|
| `PH_PATTERN` | Test harness pattern: `gray` or moving white square `move` (default checker). |
| `LODOS_FG` | Enables the layer when set to `1`, `true`, or `yes`. |
| `LODOS_FG_DEBUG` | Set to `1` to log swapchain capability scaling diagnostics. |
| `LODOS_FG_PRESET` | Scale preset: `quality` (1.5x), `performance` (2x), or default `balanced` (1.7x). |
| `LODOS_FG_OUTPUT` | Output target as `WIDTHxHEIGHT`, used when the surface extent is undefined; default fallback is 1280x720. |
| `LODOS_FG_MODE` | Set to `blit` to select linear blitting instead of FSR1 compute when available. |
| `LODOS_FG_SHARPNESS` | FSR1 RCAS sharpness from 0 to 1; default is 0.2. |
| `LODOS_FG_DUMP` | File path for a PNG capture of a presented frame. |
| `LODOS_FG_DUMP_FRAME` | Presentation count to capture when `LODOS_FG_DUMP_SEQ` is unset; default is 10. |
| `LODOS_FG_DUMP_SEQ` | Select a frame by output sequence number instead of presentation count. |
| `LODOS_FG_FRAMEGEN` | Frame generation mode: `1` duplicates after each real frame; `2` inserts a duplicate before the next real frame; `3` blends a midpoint; `5` enables midpoint mode with optical-flow diagnostics available through `LODOS_FG_FLOW_LOG=1`. |
| `LODOS_FG_FLOW_LOG` | Set to `1` with `LODOS_FG_FRAMEGEN=5` to log per-frame GPU optical flow. |
| `LODOS_FG_FPS_CAP` | Cap application presents at this FPS (valid range 5–240); unset or invalid disables the cap. |
| `LODOS_FG_FPS_FILE` | Read an integer FPS target (5–240) from this file at most once per second; a valid value overrides `LODOS_FG_FPS_CAP`, while a missing or invalid file falls back to the cap. |

Captures require the surface to support transfer source and destination usage. `present_headless` is a small presentation example, and `fsr1_offscreen` exercises the standalone compute API.

## License

The LodOS layer and standalone compute code are licensed under MIT; see the repository's `LICENSE` file. The embedded FidelityFX FSR1 algorithm and portability headers are from [GPUOpen-Effects/FidelityFX-FSR](https://github.com/GPUOpen-Effects/FidelityFX-FSR), pinned at `a21ffb8f6c13233ba336352bdff293894c706575`, and are MIT licensed; see `third_party/amd-fsr1/LICENSE`. Third-party notices and licenses are recorded in the repository's `THIRD_PARTY.md` and the relevant vendored directories.
