# LodOS Architecture

This document maps how LodOS works based on the code, build scripts, and research artifacts currently in the repository. Statements not directly verified on device or in host tests are marked `TODO(verify)`.

---

## Overview

LodOS is a rootless Linux desktop environment packaged as a single Android APK (`org.lodos.app`, `arm64-v8a`, `minSdk = 29`, `targetSdk = 28`). It runs an unprivileged Debian 13 (`trixie`, `arm64`) userland inside `proot` without Termux, Termux:X11, VNC, or kernel modifications, and renders a nested Wayland desktop (`phoc` + `phosh` or GNOME) onto an Android `SurfaceView` via a custom Rust/Smithay Wayland host (`lodos-wl`).

High-level runtime stack:

```
+-----------------------------------------------------------------------+
| Android App Process (org.lodos.app, Kotlin + JNI)                     |
|  - MainActivity / LaunchRouter / OnboardingActivity / SetupActivity   |
|  - DisplayActivity (SurfaceView + Touch/Key + IME Socket Server)      |
|  - GuestSessionService (ForegroundService, SessionController)         |
|  - JNI libs: liblodos_wl.so, liblodos_rootfs.so, lodos_native.c       |
+-----------------------------------------------------------------------+
        |                    |                    |
        | AF_UNIX            | fork/exec          | AF_UNIX
        | (wayland-0,        | (libproot.so)      | (audio.sock)
        |  ime.sock)         v                    v
        |         +-----------------------+   +--------------------+
        |         | proot Guest (Debian)  |   | liblodos_audio.so  |
        |         |  PID 1: lodos-init    |   |  (AAudio backend)  |
        |         |  - dbus + elogind     |   +--------------------+
        |         |  - phoc / phosh       |
        |         |  - pulseaudio + relay |
        |         |  - lodos-ime          |
        |         |  - Vulkan ICD / Zink  |
        |         +-----------------------+
        v
+-----------------------------------------------------------------------+
| Android Surface / Hardware                                            |
|  ANativeWindow (SurfaceView) | AAudio | /dev/kgsl-3d0 | /dev/mali0    |
+-----------------------------------------------------------------------+
```

Key design principles visible in the codebase:
- **Executables packaged as `lib*.so`**: Android `targetSdk >= 29` forbids `execve()` from app-writable `filesDir`. Native executables (`proot`, `lodos-audio`, `lodos-audio-relay`, `lodos-ime`, `lodos-init`, `systemctl`, `shm_fill`, `lodos-wl`) are staged into `<android>/app/src/main/jniLibs/arm64-v8a/` with `lib*.so` filenames (`packaging.jniLibs.useLegacyPackaging = false`, `extractNativeLibs="true"`) so Android extracts them to `applicationInfo.nativeLibraryDir` where execution is permitted.
- **Rootless PID 1 replacement**: `lodos-init` supervises guest services without `systemd`, paired with `dbus`, `elogind`, and a `systemctl` shim.
- **Direct guest GPU access where possible, IPC fallback otherwise**: Adreno devices target guest-side glibc Turnip opening `/dev/kgsl-3d0`; Mali devices target guest-side glibc PanVK-kbase opening `/dev/mali0`, with `vk-bridge` (`glibc` ICD <-> `bionic` host server) as the IPC fallback.

---

## Repository layout

| Path | Purpose |
| :--- | :--- |
| `android/` | Gradle/AGP Android application (`org.lodos.app`), Kotlin UI, lifecycle, JNI glue (`android/app/src/main/cpp/lodos_native.c`), JVM unit tests (`android/app/src/test/`). |
| `native/lodos-wl/` | Rust/Smithay Wayland host server (`liblodos_wl.so` JNI + `lodos-wl` headless/CLI binary, optional `ahb-import` and `headless` features). |
| `native/lodos-init/` | Static Rust PID 1 supervisor (`lodos-init`) and `systemctl` CLI shim for systemd-free guest sessions. |
| `native/lodos-rootfs/` | Rust tarball extractor (`tar.gz`/`tar.xz`/`tar.zst`) with JNI bindings (`liblodos_rootfs.so`) and CLI binary. |
| `native/lodos-audio/` | Rust PCM-over-Unix-socket server with `wav` (host test) and `aaudio` (Android) backends (`liblodos_audio.so`). |
| `native/lodos-audio-relay/` | Minimal Rust/libc FIFO-to-AF_UNIX relay (`liblodos_audio_relay.so`) replacing `socat`. |
| `native/lodos-ime/` | Rust guest `zwp_input_method_v2` client bridging text input over `ime.sock` (`liblodos_ime.so`). |
| `native/vk-bridge/` | Khronos `vk.xml`-generated Vulkan IPC bridge: guest ICD (`native/vk-bridge/icd/icd.c`, `native/vk-bridge/icd/wsi_wayland.c`), transport ring (`native/vk-bridge/transport/ring.c`), and host server (`native/vk-bridge/server/vkb_server.c`). |
| `native/lodos-fg/` | Vulkan instance layer (`liblodos_fg.so`) for FSR1 (`EASU` + `RCAS`) scaling, frame pacing (`native/lodos-fg/src/pace.c`), and frame generation experiments. |
| `native/elogind-shim/` | `LD_PRELOAD` C shim (`elogind_shim.c`) presenting a writable fake `/sys/fs/cgroup` to `elogind`. |
| `native/unix2abstract/` | `LD_PRELOAD` C shim (`unix2abstract.c`) rewriting path `AF_UNIX` sockets under `$LODOS_U2A_PREFIX` to abstract `@` sockets for `adb` shell-uid spikes. |
| `scripts/` | Build scripts for proot, Rust crates, Mesa/Turnip/PanVK, guest/PC/phone/tablet spike runners, and CI (`scripts/ci-native.sh`). |
| `scripts/guest/` | Guest runtime assets bundled into APK assets (`audio-start.sh`, `pulse-lodos.pa`, `lodos-session-services`). |
| `patches/` | Tracked patches against pinned upstream projects (`bionic-vulkan-wrapper`, `mesa`, `mesa-turnip`, `panvk-kbase`, `tawc`, `wlroots`). |
| `data/` | Bundled JSON metadata: Windows/Box64/Wine/DXVK compatibility presets (`data/compat/presets.json`) and Vulkan requirement tables (`data/vk-requirements/`). |
| `tools/` | Developer probes (`tools/vkprobe/`, `tools/ahbprobe/`, `tools/glesprobe/`, `tools/turnipprobe/`, `tools/segv-bt/`, `tools/vklayer-smoke/`) and Python utilities (`tools/vk-gap.py`, `tools/wlctl.py`, `tools/pe-chpe.py`). |
| `tests/` | Guest-side test fixtures (`tests/guest/input-probe.c`, bundled into APK debug/main assets). |
| `docs/research/` | Hardware probe dumps, driver notes, license analyses, and design notes. |
| `UPSTREAM.md`, `THIRD_PARTY.md` | Upstream patch submission tracker and third-party license/commit provenance table. |

Note: Third-party source clones live in an untracked `<repo>/third_party/src/` directory during builds, and compiled outputs go to an untracked `<repo>/build/` directory.

---

## Android app

The Android app (`android/app/build.gradle.kts`, `android/app/src/main/AndroidManifest.xml`) coordinates onboarding, rootfs installation, guest lifecycle, display hosting, input, audio, settings, game profiles, and bug reporting.

### Startup and routing
- `android/app/src/main/java/org/lodos/app/MainActivity.kt` queries `LaunchRouter.route(...)` (`android/app/src/main/java/org/lodos/app/LaunchRouter.kt`):
  - If `<filesDir>/rootfs` is present -> routes to Desktop (`DisplayActivity` / `GuestSessionService`).
  - Else if onboarding is incomplete -> `android/app/src/main/java/org/lodos/app/onboarding/OnboardingActivity.kt`.
  - Else -> `android/app/src/main/java/org/lodos/app/setup/SetupActivity.kt`.
- `android/app/src/main/java/org/lodos/app/onboarding/OnboardingChecks.kt` evaluates Android device-specific risks before running `proot`:
  - Android 12+ (`sdkInt >= 31`) phantom process killer warning (`ACTION_APPLICATION_DEVELOPMENT_SETTINGS` / developer options).
  - Battery optimization exemption check (`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`).
  - OEM background limit checks (e.g. Xiaomi/POCO/Redmi autostart).
- `android/app/src/main/java/org/lodos/app/storage/StorageAccess.kt` handles optional `/sdcard` bind eligibility (`MANAGE_EXTERNAL_STORAGE` on SDK >= 30, `READ`/`WRITE_EXTERNAL_STORAGE` on SDK < 30).
- `TerminalActivity` (`android/app/src/main/java/org/lodos/app/terminal/TerminalActivity.kt`, exported launcher entry `"Linux Terminal"`) provides a standalone shell using Termux's `terminal-view` and `terminal-emulator` AARs (`TerminalLaunchSpec.kt`), checking `<filesDir>/rootfs/etc/debian_version`.
- `ProbeActivity` (`android/app/src/main/java/org/lodos/app/ProbeActivity.kt`) and `BlackActivity` (`android/app/src/main/java/org/lodos/app/BlackActivity.kt`) are exported diagnostic/test activities; `ProbeActivity` invokes `probeDmaHeapNative()` in `android/app/src/main/cpp/lodos_native.c` to test `/dev/dma_heap/system` open + `DMA_HEAP_IOCTL_ALLOC`.

### Rootfs installation and setup
- `android/app/src/main/java/org/lodos/app/setup/SetupState.kt` defines `SetupStateMachine`.
- `android/app/src/main/java/org/lodos/app/setup/RootfsInstaller.kt` drives `RootfsRepo` (`HttpRootfsRepo.kt` or `FakeRootfsRepo.kt`), checking free space (`RootfsSpace.kt`), downloading the archive, verifying SHA-256 against `android/app/src/main/assets/rootfs-manifest.json`, and extracting via JNI (`native/lodos-rootfs/src/jni.rs`).

### Session, settings, device classification, and game mode
- `android/app/src/main/java/org/lodos/app/session/GuestSessionService.kt` is a `foregroundServiceType="specialUse"` service that owns the running desktop guest via `SessionController.kt` and `JvmProcessRunner.kt`, rotates logs via `LogRotator.kt`, and manages `AudioBridge.kt`.
- `android/app/src/main/java/org/lodos/app/session/SessionController.kt` supervises the `proot` child process: sends `SIGTERM` then `SIGKILL` after `stopTimeoutMs` (5000 ms), restarts unexpected non-zero exits with exponential backoff (`maxRestarts = 3`, `backoffBaseMs = 1000`), and resets the restart budget after `stableMs` (60,000 ms).
- `android/app/src/main/java/org/lodos/app/session/DesktopLaunchPlan.kt` builds the deterministic launch sequence (`EnsureRunDir` -> `StartDisplayActivity` -> `WaitForSocket` -> `StartGuest`).
- `android/app/src/main/java/org/lodos/app/settings/SettingsActivity.kt`, `LodosSettings.kt`, and `SettingsEnv.kt` map persisted UI, keyboard, lite-mode, GPU-driver, and `lodos-fg` preferences into guest environment variables (`LODOS_UI`, `LODOS_GPU_DRIVER`, `LODOS_FG`, `XKB_DEFAULT_LAYOUT`).
- `android/app/src/main/java/org/lodos/app/device/DeviceClass.kt` + `AndroidDeviceFacts.kt` classify devices by `smallestWidthDp >= 600` (`PHONE` -> `mobile` UI; `TABLET` -> `gnome` UI) and GPU/SoC string (`MALI` -> `panvk`, `ADRENO` -> `turnip`, `OTHER` -> `none`).
- `android/app/src/main/java/org/lodos/app/lite/LiteMode.kt` (`AndroidDeviceSpec.kt`, `LiteModeStore.kt`) computes low-RAM tier profiles and generates `99-lodos.gschema.override` + guest env vars.
- `android/app/src/main/java/org/lodos/app/compat/CompatPresets.kt` loads `data/compat/presets.json` for `box64-wow64` and `hangover-arm64ec` (`HODLL64=libarm64ecfex.dll`) Wine/DXVK environments.
- `android/app/src/main/java/org/lodos/app/game/` (`GameProfilesActivity.kt`, `GameLaunch.kt`, `WinePrefixPlan.kt`, `FpsAutoController.kt`, `ThermalFpsGovernor.kt`, `AndroidThermalSource.kt`) manages per-game launch environments and thermal-headroom FPS throttling (writes target FPS to `<filesDir>/run/fps_target` when `LODOS_FPS_AUTO=1`).
- `android/app/src/main/java/org/lodos/app/bugreport/` (`BugReportCollector.kt`, `BugReport.kt`, `Redactor.kt`, `GuestLogTail.kt`, `BugReportFileProvider.kt`) collects redacted logs and device info into shareable zip reports.

---

## Guest (rootfs, proot, init)

### Rootfs sourcing and extraction
- `scripts/fetch-rootfs.sh` fetches minimal Debian 13 (`trixie`, `arm64` or `amd64`) tarballs from `images.linuxcontainers.org` (with Docker Hub `debian:trixie` fallback) and verifies SHA-256 sums.
- On Android, `native/lodos-rootfs/src/lib.rs` and `native/lodos-rootfs/src/jni.rs` (`liblodos_rootfs.so`) unpack `.tar.gz` (`flate2` + `zlib-rs`), `.tar.xz` (`xz2`), and `.tar.zst` (`zstd`) archives in-process with path-traversal guards.

### proot execution
- `scripts/build-proot.sh` cross-compiles Termux's `proot` + static `talloc` for Android API 29 (`libproot.so`, `libproot-loader.so`).
- `android/app/src/main/java/org/lodos/app/guest/GuestLaunch.kt` constructs the host-side `PROOT_LOADER` / `PROOT_TMP_DIR` env and sanitized `/usr/bin/env -i` guest argv:
  - Runs `libproot.so -0 -r <filesDir>/rootfs --link2symlink --sysvipc --kill-on-exit`.
  - Binds `/dev`, `<shmDir>:/dev/shm`, `/proc`, `/sys`, `<filesDir>/run:/run/lodos`, optional `/sdcard` (`StorageAccess.kt`), GPU device node + driver dir, `<filesDir>/display/wayland-0:/run/lodos-host/wayland-0`, and optional `lodos-ime` binary (`/usr/local/bin/lodos-ime` via `android/app/src/main/java/org/lodos/app/session/ImeBinds.kt`).
  - Note: For `adb` shell-uid spikes (`scripts/phone-run.sh`), `native/unix2abstract/unix2abstract.c` rewrites `AF_UNIX` paths under `/tmp/xdg` to abstract `@` sockets because shell uid lacks SELinux permission to bind path sockets in `/data/local/tmp`. App-uid processes bind normal path sockets in `<filesDir>/run` and `<filesDir>/display`.

### Systemd-free init (`lodos-init`)
- `native/lodos-init/` builds static musl binaries (`scripts/build-init.sh`) for `lodos-init` and `systemctl`.
- `GuestLaunch` invokes `/sbin/lodos-init --target=lodos-phosh.target --log=/tmp/lodos-desk/init.log --stop-timeout-ms=3000` (`DesktopLaunchPlan.kt`).
- `native/lodos-init/src/` (`native/lodos-init/src/supervisor.rs`, `native/lodos-init/src/graph.rs`, `native/lodos-init/src/unit.rs`, `native/lodos-init/src/protocol.rs`, `native/lodos-init/src/bin/systemctl.rs`) acts as subreaper PID 1, manages unit dependency graphs, restarts services with backoff, and handles `systemctl` control commands over its Unix socket.
- `scripts/guest-init.sh` documents the Debian guest package configuration: `sysvinit-core`, `elogind`, `libpam-elogind`, `dbus-x11` (removing `systemd`, `systemd-sysv`, `dbus-user-session`, `libpam-systemd`), paired with `native/elogind-shim/elogind_shim.c` (`liblodos_elogind_shim.so`) where a fake `/sys/fs/cgroup` is needed.

---

## Display path

LodOS uses a two-layer Wayland architecture on Android: the host Wayland server `lodos-wl` owns the Android `SurfaceView` (`ANativeWindow`), and a nested Wayland compositor (`phoc` using patched `wlroots`) runs inside the `proot` guest.

```
[Guest App (e.g. foot, GTK/Qt, Wine)]
        |  Wayland (wl_shm / dmabuf)
        v
[Nested Compositor: phoc (wlroots)]  <-- patched wlroots (0001 nodrm gles2+shm readback,
        |                                0002 revert 0-size layer-shell check)
        |  Wayland client on /run/lodos-host/wayland-0
        |  (wl_shm buffers; WLR_BACKENDS=wayland)
        v
[Host Wayland Server: lodos-wl (Rust / Smithay)]
        |  Android backend: ANativeWindow_lock + memcpy + unlockAndPost
        |  Headless backend (PC): RGBA8888 Framebuffer + PPM dump
        v
[DisplayActivity SurfaceView / ANativeWindow]
```

Key implementation details:
- **Host server (`native/lodos-wl/src/lib.rs`)**: Built with `smithay` (`wayland_frontend` feature). Advertises `wl_compositor`, `wl_subcompositor`, `wl_shm` (`ARGB8888`, `XRGB8888`, `ABGR8888`, `XBGR8888`), `xdg_wm_base`, `zxdg_decoration_manager_v1`, `wl_seat`, and `wl_output` / `zxdg_output_manager_v1`.
- **Android window handoff**: `DisplayActivity.kt` passes `holder.surface` and `<filesDir>/display/wayland-0` via JNI (`start()`, `releaseWindow()`, `stop()`). Currently the Android backend copies committed `wl_shm` buffers into the `ANativeWindow`.
- **Zero-copy AHB step (`native/lodos-wl/src/ahb_import.rs`)**: Behind the `ahb-import` feature, `lodos-wl` includes a port of `tawc`'s `AHardwareBuffer` -> `EGLImage` (`eglGetNativeClientBufferANDROID` / `eglCreateImageKHR`) -> `GL_TEXTURE_EXTERNAL_OES` importer, plus `native/lodos-wl/src/bin/ahb_selftest.rs`. Wiring end-to-end AHB/dmabuf zero-copy scanout into `DisplayActivity` is ongoing (`TODO(verify)` end-to-end phone zero-copy status).
- **Nested `phoc` / `wlroots`**: `DesktopLaunchPlan.kt` defaults `WLR_BACKENDS=wayland`, `WLR_RENDERER=pixman`, `WLR_NO_HARDWARE_CURSORS=1`, with `CompositorIni.kt` pinning the nested output mode (`phoc.ini`). For GPU-accelerated compositing without `/dev/dri`, `patches/wlroots/0001-lodos-nodrm-gles2-shm-readback.patch` enables `LODOS_WLR_NODRM=1` surfaceless GLES2 + `glReadPixels` SHM readback.
- **Headless PC testing**: With `--features headless`, `native/lodos-wl/src/framebuffer.rs` composites toplevel `wl_shm` buffers in RAM and `native/lodos-wl/src/ctl.rs` exposes a control socket driven by `tools/wlctl.py`.

---

## Input path (touch, keyboard, IME)

LodOS supports direct touch/hardware key events through `lodos-wl`'s `wl_seat` and soft-keyboard Unicode text input through a dedicated `ime.sock` bridge.

```
1. Touch & Hardware Keys:
   [Android SurfaceView MotionEvent / KeyEvent]
        |  TouchMapper.map(...) / dispatchKeyEvent(...)
        v
   [DisplayActivity JNI touch() / key()]
        |  input_map::touch_slot / touch_action / evdev_key
        v
   [lodos-wl wl_seat (wl_touch / wl_keyboard)] --> [Nested phoc] --> [Guest App]

2. Android Soft Keyboard (IME, when KeyboardMode.ANDROID_IME):
   [Android IME / LodosInputConnection] <--(show/hide)--> [ImeSocketServer (<filesDir>/run/ime.sock)]
        |  Base64 line protocol (commit/preedit/delete/key/surrounding)        ^
        +---------------------------------------------------------------------+
                                                                              |
                                   [Guest /usr/local/bin/lodos-ime] <---------+
                                       |  zwp_text_input_v3 / zwp_input_method_v2
                                       v
                                   [phoc] <--> [Focused Guest App]
```

Key files and behavior:
- **Touch mapping**: `android/app/src/main/java/org/lodos/app/input/TouchMapper.kt` normalizes `MotionEvent` coordinates from view dimensions to `1080x2400` output coordinates and maps `ACTION_DOWN`/`POINTER_DOWN`, `ACTION_UP`/`POINTER_UP`, `ACTION_MOVE`, and `ACTION_CANCEL`. `native/lodos-wl/src/input_map.rs` maps Android pointer IDs to Wayland touch slots and Android `KeyEvent` codes to Linux evdev keycodes.
- **IME bridge**: Implemented across `ImeProtocol.kt`, `ImeSession.kt`, `ImeSocketServer.kt`, `ImeVisibility.kt`, `LodosInputConnection.kt`, and `LodosInputEditor.kt` on Android, and `native/lodos-ime/src/` (`proto.rs`, `client.rs`, `im.rs`, `keys.rs`, `text.rs`) in the guest. `ImeProtocol.kt` encodes/decodes UTF-8 Base64 line messages (`hello 1`, `show <purpose>`, `hide`, `commit <b64>`, `preedit <b64> <cursor>`, `delete <before> <after>`, `key <name>`, `surrounding <b64> <cursor> <anchor>`).
- **Keyboard modes**: `KeyboardMode.kt` / `DisplayActivity.kt` distinguish `ANDROID_IME` (app runs `ImeSocketServer` and guest binds `/usr/local/bin/lodos-ime` via `ImeBinds.kt` when `LODOS_IME=1`) from `GUEST_OSK` (in-guest `squeekboard`). `KeyboardLayout.kt` and `scripts/lib/keyboard-env.sh` map locale/XKB layout settings (`XKB_DEFAULT_LAYOUT`).

---

## Audio path

Guest audio uses PulseAudio's pipe sink inside `proot`, forwarded through a FIFO-to-AF_UNIX relay to a native Android AAudio server running in app space.

```
[Guest Audio App (PULSE_SERVER=unix:/run/lodos/pulse/native.sock)]
        |
        v
[PulseAudio (scripts/guest/pulse-lodos.pa)]
  module-pipe-sink -> /run/lodos/pulse/sink.fifo (s16le, 48000 Hz, 2 ch)
        |
        v
[lodos-audio-relay (or socat fallback)]  <-- scripts/guest/audio-start.sh
        |  AF_UNIX stream -> /run/lodos/audio.sock (<filesDir>/run/audio.sock)
        v
[liblodos_audio.so (native/lodos-audio/)]  <-- started by AudioBridge.kt
        |  LODOS_AUDIO_BACKEND=aaudio (Android) | wav (PC host test)
        v
[Android AAudio Output]
```

Key files:
- `android/app/src/main/java/org/lodos/app/session/AudioBridge.kt`: Starts `liblodos_audio.so` (`LODOS_AUDIO_SOCK=<filesDir>/run/audio.sock`, `48000` Hz, `2` ch, `aaudio`) before launching `proot` and waits up to 1s for the socket to appear.
- `native/lodos-audio/src/lib.rs` and `native/lodos-audio/src/main.rs`: Accepts PCM stream connections on `LODOS_AUDIO_SOCK` and writes frames to AAudio (`ndk` crate behind `feature = "android"`) or a `.wav` file (`WavBackend` for PC tests).
- `native/lodos-audio-relay/src/main.rs`: FIFO reader that blocks in `poll` while nothing plays, with automatic socket reconnect; on backpressure it drops whole chunks rather than stalling PulseAudio, and never cuts a chunk (that would shift the channels).
- `scripts/guest/audio-start.sh` and `scripts/guest/pulse-lodos.pa`: Guest launcher (drops to uid/gid 65534 via `setpriv` if started as root) that runs `pulseaudio -n` with `module-pipe-sink` + `module-native-protocol-unix` and connects `lodos-audio-relay` (falling back to `socat`).
- `scripts/guest/lodos-session-services` (installed and started by `SessionServices.kt`): starts sound, the secret store (`gnome-keyring`), the desktop portals and the user's autostart entries, which other distributions leave to `systemd --user` and `gnome-session`. The portal is not D-Bus activated because its GTK backend would wait for it until a timeout. PC test: `scripts/pc-session-services-test.sh`.

---

## GPU paths (Adreno Turnip, Mali PanVK-kbase, zink, vk-bridge fallback)

LodOS selects the guest Vulkan/OpenGL path in `android/app/src/main/java/org/lodos/app/device/GuestGpuEnv.kt` based on `LODOS_GPU_DRIVER` (from `DeviceClass.kt` or `SettingsActivity.kt`). OpenGL on top of Vulkan uses Mesa **Zink** (`MESA_LOADER_DRIVER_OVERRIDE=zink`).

```
1. Adreno (LODOS_GPU_DRIVER=turnip, /dev/kgsl-3d0 present):
   [Guest App / Zink / DXVK]
        |  VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lodos_freedreno_glibc.json
        v
   [libvulkan_freedreno.so (glibc Turnip)] --ioctl--> [/dev/kgsl-3d0]

2. Mali primary (LODOS_GPU_DRIVER=panvk, /dev/mali0 + <filesDir>/gpu/panvk present):
   [Guest App / Zink / DXVK]
        |  VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json
        v
   [libvulkan_panfrost.so (glibc PanVK-kbase)] --ioctl--> [/dev/mali0]

3. vk-bridge fallback (when direct ICD is absent/unsupported):
   [Guest App / Zink]
        |  libvulkan_lodos.so (native/vk-bridge/icd/icd.c + wsi_wayland.c)
        |  memfd SPSC ring + futex + SEQPACKET SCM_RIGHTS
        v
   [vkb_server (native/vk-bridge/server/vkb_server.c)]
        |  dlopen / wraps Bionic Vulkan
        v
   [libvulkan_lodos_mali.so (bionic-vulkan-wrapper)] --> [Android Mali libvulkan.so]
```

### Adreno Turnip
- Built for glibc aarch64 by `scripts/build-turnip-glibc.sh` (from Mesa `mesa-26.2.5`, applying `patches/mesa-turnip/0001-export-android-icd-symbols.patch` so `vk_icd*` symbols are exported alongside `HMI`). Also `scripts/build-turnip-android.sh` builds an NDK Bionic copy (`<repo>/build/turnip/libvulkan_freedreno.so`), which `android/app/build.gradle.kts` (`stageTurnip`) optionally packages into `jniLibs` and `TurnipIcd.kt` points `VK_ICD_FILENAMES` to for host processes.
- In guest mode, `GuestGpuEnv.kt` binds `/dev/kgsl-3d0` into `proot` and sets `VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lodos_freedreno_glibc.json` and `MESA_LOADER_DRIVER_OVERRIDE=zink` (unsetting `TU_DEBUG` in `GuestLaunch.kt`).

### Mali PanVK-kbase
- Two build scripts exist in the repo:
  - `scripts/build-panvk-jim-glibc.sh`: Cross-builds JimVulkan/mali-panvk (`58f2c55854bd48b18df756edb11f187af9cd2fde`, Mesa `27.0.0-devel`, MIT repo; `kbase_kmod.c` header also bears `XclipseTools`, see `docs/research/kbase-license.md`) for Mali-G720/CSF (`/dev/mali0`).
  - `scripts/build-panvk-kbase-glibc.sh`: Cross-builds Mesa `26.3.0-devel` (`5a07217f034b3e50d8c7c7794f97a2df1742613b`) with zenithblue-oss/panvk-kbase-android (`cf70e02b918e1864cbcd746a7fefa57b96c673ce`) — **local-only** because upstream lacks a `LICENSE` file (`patches/panvk-kbase/README.md`).
- APK packaging (`android/app/build.gradle.kts`, `-Plodos.panvkDir=...`) is opt-in: `stagePanvkAssets` places `libvulkan_panfrost.so`, `*icd*.json`, and `manifest.txt` into `<apk>/assets/panvk/`. At runtime, `BundledDriverInstaller.kt` (and `SettingsActivity.kt` / `DriverImport.kt` for manual imports) installs them to `<filesDir>/gpu/panvk/`, which `GuestGpuEnv.kt` binds to `/opt/lodos-gpu/panvk`. End-to-end phone execution of PanVK-kbase is still under verification (`TODO(verify)`).

### Zink (OpenGL over Vulkan)
- `GuestGpuEnv.kt` sets `MESA_LOADER_DRIVER_OVERRIDE=zink` when Turnip or PanVK is active.
- For rootless guests without `/dev/dri` render nodes, `patches/mesa/0001-egl-wayland-zink-kopper-without-render-node.patch` (built by `scripts/build-mesa-pc.sh` / `scripts/pc-build-mesa-gpu-guest.sh`) honors `LIBGL_KOPPER_DRI2=1` in Wayland EGL.

### `vk-bridge` fallback and `lodos-fg`
- **Codegen (`native/vk-bridge/gen/gen.py`, `native/vk-bridge/gen/rpcgen.py`)**: Parses `<repo>/third_party/src/Vulkan-Headers/registry/vk.xml` and command lists (`native/vk-bridge/gen/cmds.txt`, `native/vk-bridge/gen/cmds_icd.txt`, `native/vk-bridge/gen/cmds_e2e.txt`) to emit C marshalers, RPC stubs, and roundtrip tests.
- **Transport (`native/vk-bridge/transport/ring.c`, `native/vk-bridge/transport/sock.c`)**: Per-thread SPSC `memfd` shared-memory rings with adaptive spin + futex wakeups and `AF_UNIX` `SOCK_SEQPACKET` `SCM_RIGHTS` fd passing (`sync_fd`, `memfd` shadow mappings).
- **Guest ICD & WSI (`native/vk-bridge/icd/icd.c`, `native/vk-bridge/icd/wsi_wayland.c`, `native/vk-bridge/icd/lodos_icd.json`)**: Keeps WSI (`VK_KHR_surface`, `VK_KHR_wayland_surface`, `VK_KHR_swapchain`) inside the guest ICD; present copies the readback buffer into a `wl_shm` Wayland buffer.
- **Host server (`native/vk-bridge/server/vkb_server.c`)**: Replays batched `vkCmd*` streams and individual RPCs against host Vulkan, optionally wrapped by `libvulkan_lodos_mali.so` (`scripts/build-vk-layer.sh`, `patches/bionic-vulkan-wrapper/`), which adds GPU compute BC1–BC7 decoding and Mali SPIR-V passes without `libcutils.so`.
- **`lodos-fg` (`native/lodos-fg/`)**: Standalone Vulkan instance layer (`native/lodos-fg/src/layer.c`) providing FSR1 (`native/lodos-fg/third_party/amd-fsr1/ffx_fsr1.h`, `native/lodos-fg/shaders/easu.comp`, `native/lodos-fg/shaders/rcas.comp`, `native/lodos-fg/src/fsr1_core.c`) scaling, frame pacing (`native/lodos-fg/src/pace.c`), and optical-flow/blend frame generation (`native/lodos-fg/flow/`, `native/lodos-fg/flow-gpu/`, `native/lodos-fg/src/fg_flow.c`, `native/lodos-fg/src/fg_blend.c`).

---

## Build system

All native Android components target `aarch64-linux-android` API 29 with 16 KB ELF page-size flags where applicable (`-Wl,-z,max-page-size=16384`, `-Wl,-z,common-page-size=16384`), configured in `android/app/build.gradle.kts` and `scripts/`.

- **Gradle (`android/app/build.gradle.kts`)**:
  - Compiles Kotlin (`jvmTarget = 17`, `compileSdk = 36`, `targetSdk = 28`) and JNI C (`android/app/src/main/cpp/CMakeLists.txt`).
  - `preBuild` automatically invokes:
    - `stageAudioDaemon`: `scripts/build-audio-relay.sh` + `scripts/build-rs.sh native/lodos-audio` -> `liblodos_audio.so`, `liblodos_audio_relay.so`.
    - `stageImeClient`: `scripts/build-lodos-ime.sh aarch64` -> `liblodos_ime.so`.
    - `stageTermuxJni`: `scripts/build-termux-jni.sh` -> 16 KB-aligned `libtermux.so`.
    - `stageTurnip`: copies Turnip `.so` if present in build dir (warns and skips if absent).
  - `merge*Assets` depends on `stagePanvkAssets` (opt-in via `-Plodos.panvkDir=<dir>`, generating `manifest.txt` with SHA-256).
  - Bundles `data/compat`, `scripts/guest`, and `tests/guest` as Android assets.
- **Native staging (`scripts/stage-jnilibs.sh`)**: Builds and stages all remaining Android binaries/libraries (`lodos-rootfs`, `lodos-audio`, `lodos-audio-relay`, `lodos-ime`, `lodos-init`, `systemctl`, `libelogind_shim.so`, plus prebuilt `proot`, `lodos-wl`, `shm_fill`) into `<android>/app/src/main/jniLibs/arm64-v8a/`.
- **Individual build scripts**: `scripts/build-proot.sh`, `scripts/build-proot-pc.sh`, `scripts/build-rs.sh`, `scripts/build-xkbcommon.sh`, `scripts/build-init.sh`, `scripts/build-audio-relay.sh`, `scripts/build-lodos-ime.sh`, `scripts/build-shm-fill.sh`, `scripts/build-vk-layer.sh`, `scripts/build-turnip-android.sh`, `scripts/build-turnip-glibc.sh`, `scripts/build-panvk-jim-glibc.sh`, `scripts/build-panvk-kbase-glibc.sh`, `scripts/build-mesa-pc.sh`.
- **Cross-compilation configs**: `scripts/cross/android-arm64.ini`, `scripts/cross/aarch64-linux-gnu.ini`, `scripts/cross/vk-layer.map`.

---

## Patches and upstream

Third-party source trees are never committed; LodOS keeps diffs under `patches/` against pinned upstream commits recorded in `THIRD_PARTY.md` and `UPSTREAM.md`:

- `patches/bionic-vulkan-wrapper/` (`0001-lodos-android-mali-build.patch`, `0002-lodos-no-cutils-icd-exports.patch`): NDK r30 Mali-only build without `libdrm`/`X11`/`libcutils.so`, exporting only `vk_icd*`.
- `patches/mesa/` (`0001-egl-wayland-zink-kopper-without-render-node.patch`): Honors `LIBGL_KOPPER_DRI2=1` in Wayland EGL when `/dev/dri` is absent.
- `patches/mesa-turnip/` (`0001-export-android-icd-symbols.patch`): Exports `vk_icd*` symbols in Mesa's Android version script.
- `patches/panvk-kbase/`: Documents the local-only zenithblue-oss/panvk-kbase-android build flow (`patches/panvk-kbase/README.md`); carries no tracked kbase source patches.
- `patches/tawc/` (`0001-tawcroot-chdir-to-rootfs-when-cwd-outside-view.patch`): Fixes `getcwd() == ENOENT` in `tawcroot` when started from outside the guest rootfs.
- `patches/wlroots/` (`0001-lodos-nodrm-gles2-shm-readback.patch`, `0002-revert-layer-shell-0-dimension-anchor-check.patch`): Enables surfaceless GLES2 + SHM readback under `LODOS_WLR_NODRM=1` and reverts wlroots's 0-size layer-shell error required by `phosh` 0.46.

Patch documentation hygiene is enforced by `scripts/check-patches.sh` and `scripts/check-patch-docs.py`.

---

## Testing

LodOS separates pure-PC tests from device/GPU integration spikes:

- **Host Rust tests (`scripts/ci-native.sh`)**: Runs `cargo test --locked` on `native/lodos-init`, `native/lodos-rootfs`, `native/lodos-audio`, `native/lodos-audio-relay`, `native/lodos-wl` (`--features headless`), and `native/lodos-ime`, plus `native/vk-bridge/test/desc_template_test.sh` when `Vulkan-Headers` is present.
- **Android JVM unit tests (`android/app/src/test/`)**: Pure-JVM JUnit4 tests covering routing (`LaunchRouterTest.kt`), setup/rootfs (`RootfsInstallerTest.kt`, `SetupStateTest.kt`), GPU/device detection (`DeviceClassTest.kt`, `GuestGpuEnvTest.kt`, `BundledDriverInstallerTest.kt`, `TurnipIcdTest.kt`), input/IME (`TouchMapperTest.kt`, `ImeProtocolTest.kt`, `KeyboardLayoutTest.kt`), compat/game (`CompatPresetsTest.kt`, `ThermalFpsGovernorTest.kt`), session (`DesktopLaunchPlanTest.kt`, `AudioBridgeTest.kt`), lite mode (`LiteModeTest.kt`), and bug reports (`RedactorTest.kt`, `BugReportTest.kt`).
- **GitHub Actions CI (`.github/workflows/ci.yml`)**: Runs `scripts/ci-native.sh` and `./gradlew testDebugUnitTest` on `ubuntu-latest`.
- **`vk-bridge` & `lodos-fg` fixtures**: C/shell test suites under `native/vk-bridge/test/` (`ring_bench.c`, `transport_test.c`, `roundtrip.c`, `e2e_test.c`, `host_*.sh`) and `native/lodos-fg/test/` + `native/lodos-fg/flow*/`.
- **Vulkan & PE/ARM64EC tools**: `tools/vk-gap.py` compares `vulkaninfo --json` (e.g. `docs/research/mali-g720-vk.json`) against `data/vk-requirements/dxvk-2.7.1.json` and `data/vk-requirements/vkd3d-proton-3.1.json`. `tools/pe-chpe.py` inspects PE32+ load-config `CHPEMetadataPointer` metadata to verify ARM64EC/CHPE binaries used by Hangover (`scripts/fetch-hangover.sh`, `scripts/guest-hangover-dxvk.sh`).
- **PC / Phone / Tablet spikes**:
  - PC headless guest + nested `phoc`/`phosh`: `scripts/pc-guest.sh`, `scripts/pc-desktop.sh`, `scripts/pc-phoc-gles.sh`, `scripts/pc-phosh-gpu.sh`, `scripts/pc-audio-test.sh`, controlled via `tools/wlctl.py` and rendered to PNG via `scripts/ppm2png.py`.
  - Phone (`adb` shell uid / app uid): `scripts/phone-rootfs.sh`, `scripts/phone-run.sh`, `scripts/phone-desktop.sh`, `scripts/phone-audio-test.sh`, `scripts/phone-input-test.sh`, `scripts/phone-guest-panvk.sh`, `scripts/guest-box64.sh`.
  - Tablet (Adreno Turnip): `scripts/tablet-guest-turnip.sh`, `scripts/tablet-guest-zink.sh`, `scripts/tablet-glmark2.sh`, `scripts/tablet-phosh-gpu.sh`, `scripts/tablet-ahb-selftest.sh`.
  - Standalone probes: `tools/vkprobe/`, `tools/ahbprobe/`, `tools/glesprobe/`, `tools/turnipprobe/`, `tools/vklayer-smoke/`, `tools/segv-bt/`, `tests/guest/input-probe.c`.

---

## Known limits

Rootless Android constraints and current implementation gaps documented in code/research:
- **OS/kernel limits (unsolvable without root)**: No `systemd`, `flatpak`/`snap`/`docker`/`podman` (no user namespaces), kernel anticheat, VA-API hardware video decode, raw sockets / `<1024` privileged ports, VPN/kernel modules, or direct USB/Bluetooth passthrough.
- **16 KB page-size support**: Android binaries use 16 KB ELF alignment flags, while guest Linux compatibility on 16 KB-page devices remains `TODO(verify)`.
- **Display & WSI copy paths**: `lodos-wl` currently copies `wl_shm` buffers into `ANativeWindow` on Android, and `native/vk-bridge/icd/wsi_wayland.c` performs readback + `wl_shm` copy on present; full zero-copy AHB/dmabuf scanout is not yet wired end-to-end (`TODO(verify)`).
- **`vk-bridge` limits**: `native/vk-bridge/gen/gen.py` notes `pNext` chains are limited/asserted on unsupported structs; mapped memory uses `memfd` shadow copies (`native/vk-bridge/NOTES.md`).
- **Mali driver gaps**: The stock Mali-G720 blob lacks `VK_EXT_robustness2`, `textureCompressionBC`, `shaderClipDistance`, `shaderCullDistance`, `multiViewport`, and `fillModeNonSolid` needed by stock DXVK 2.7.1 / vkd3d-proton 3.1 (`docs/research/dxvk-vkd3d-gap.md`). Direct PanVK-kbase execution and `kbase_kmod.c` licensing clearance remain open (`docs/research/kbase-license.md`, `TODO(verify)`).
- **`elogind` cgroups**: Inside `proot` without writable cgroup2, `elogind` cannot track sessions/polkit cleanly (`native/elogind-shim/elogind_shim.c` provides a minimal shim).

---

## Glossary

- **AHB (`AHardwareBuffer`)**: Android's cross-process GPU-shareable buffer handle, used for zero-copy Vulkan/GLES texture import (`tools/ahbprobe/`, `native/lodos-wl/src/ahb_import.rs`).
- **BCn**: Block Compression texture formats (`BC1`–`BC7`) expected by Direct3D/DXVK; missing on Mali-G720 and decoded via compute shaders in `bionic-vulkan-wrapper`.
- **DXVK / vkd3d-proton**: Vulkan translation layers for Direct3D 9/10/11 (DXVK) and Direct3D 12 (vkd3d-proton) on Wine/Hangover.
- **KGSL**: Qualcomm Adreno kernel graphics support layer (`/dev/kgsl-3d0`), opened directly by guest Turnip.
- **kbase**: ARM Mali kernel driver interface (`/dev/mali0`), targeted by PanVK-kbase builds (`scripts/build-panvk-jim-glibc.sh`, `scripts/build-panvk-kbase-glibc.sh`).
- **`lodos-fg`**: LodOS Vulkan instance layer for FSR1 upscaling and frame generation (`native/lodos-fg/`).
- **`lodos-init`**: Custom Rust PID 1 supervisor replacing `systemd` inside `proot` (`native/lodos-init/`).
- **`lodos-wl`**: Custom Rust/Smithay Wayland host server bridging guest Wayland compositors to Android's `SurfaceView` (`native/lodos-wl/`).
- **PanVK**: Open-source Mesa Vulkan driver for ARM Mali GPUs.
- **Phoc / Phosh**: Mobile Wayland compositor (`wlroots`-based `phoc`) and touch shell (`phosh`) used as the phone desktop UI.
- **proot**: Userspace `ptrace`/seccomp chroot/bind-mount virtualization tool (`libproot.so`) enabling rootless Debian execution.
- **SCM_RIGHTS**: `AF_UNIX` ancillary data mechanism used to pass file descriptors (`memfd`, `sync_fd`, DMA-BUF) across process boundaries.
- **Turnip**: Open-source Mesa Freedreno Vulkan driver for Qualcomm Adreno GPUs.
- **`vk-bridge`**: LodOS's `vk.xml`-generated guest `glibc` ICD <-> host `bionic` Vulkan IPC bridge (`native/vk-bridge/`).
- **Zink**: Mesa Gallium driver translating OpenGL calls onto Vulkan.
