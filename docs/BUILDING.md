# Building LodOS

This guide documents how to build the LodOS Android APK, native C/Rust components, Debian guest rootfs, and GPU drivers directly from the scripts in this repository.

The `play` flavor targets API 35. The `games` flavor targets API 28 for the Wine W^X execution path, uses the `LodOS Games` label, and is for sideloading only; do not distribute it through Google Play. Build it with `:app:assembleGamesDebug`.

---

## Prerequisites

All host builds target **Linux x86_64** and produce **arm64 (`aarch64`)** Android/Linux artifacts (unless noted for PC testing).

### Toolchains & SDKs
- **Java**: JDK 17 (`java -version`).
- **Android SDK & NDK** (configured via `android/app/build.gradle.kts` and `orch/env.sh`):
  - Android SDK platforms 33–36 (`compileSdk = 36`, `targetSdk = 35`, `minSdk = 29`).
  - Android SDK `build-tools` `35.0.0`.
  - **Android NDK r30** (`30.0.16248370`, override with `ANDROID_NDK` or `ANDROID_NDK_HOME`).
  - CMake `4.1.2` (required by `android/app/build.gradle.kts` `externalNativeBuild`).
  - Gradle `8.11.1` (via `android/gradlew`, AGP `8.9.3`, Kotlin `2.1.21`).
- **Rust**: `rustup` + `cargo` (MSRV tested with 1.97+) and `cargo-ndk`:
  - `aarch64-linux-android` target (for `scripts/build-rs.sh`).
  - `aarch64-unknown-linux-musl` and `x86_64-unknown-linux-musl` targets (for static guest binaries in `scripts/build-init.sh`, `scripts/build-lodos-ime.sh`, `scripts/build-audio-relay.sh`).
  - `rust-lld` (included with `rustup` / Rust toolchain).
- **Host C/C++ & Build Tools**:
  - `gcc` / `clang`, `lld`, `make`, `cmake`, `meson`, `ninja`, `pkg-config`, `glslangValidator`, `file`, `strip`, `tar`, `xz`, `curl`, `git`.
  - Python 3 with `mako` and `pyyaml` (needed by Mesa builds; `scripts/build-vk-layer.sh` checks `import mako, yaml`).
  - For host headless `lodos-wl` tests (`scripts/ci-native.sh`): `libxkbcommon-dev` (or distro equivalent).
  - For device deployment/testing: `adb` (Android platform-tools) and a USB-debugging-enabled `arm64` Android 10+ device.

### Environment setup
Source the repository environment script or set `ANDROID_NDK` / `ANDROID_HOME` manually:

```bash
export ANDROID_HOME="$HOME/development/android"
export ANDROID_NDK="$ANDROID_HOME/ndk/30.0.16248370"
export ANDROID_NDK_HOME="$ANDROID_NDK"
export PATH="$ANDROID_NDK/toolchains/llvm/prebuilt/linux-x86_64/bin:$HOME/.cargo/bin:$PATH"
```

Note: Do not commit personal device serials or local paths. Store `ANDROID_SERIAL` only in gitignored local config or shell environment.

---

## Quick start

Run the pure-PC self-test suite first (no device, GPU, or network needed):

```bash
bash scripts/selftest.sh
```

Build the core native artifacts, stage `jniLibs`, and assemble the debug APK:

```bash
# 1. Build Android proot + static talloc (~1-2 min, fetches ~2 MB)
bash scripts/build-proot.sh

# 2. Build Android Wayland host library + test client (~1-3 min)
bash scripts/build-rs.sh native/lodos-wl
bash scripts/build-shm-fill.sh

# 3. Build and stage all remaining native libraries/binaries into jniLibs
bash scripts/stage-jnilibs.sh

# 4. Assemble the debug APK (Gradle also stages audio, IME, Termux JNI, and optional Turnip)
cd android && ./gradlew assemblePlayDebug
```

Approximate output: `<repo>/android/app/build/outputs/apk/play/debug/app-play-debug.apk` (size depends on whether optional GPU drivers are staged; base native jniLibs add roughly ~15–20 MB).

---

## Android app

The Android Gradle project lives under `android/` (`android/build.gradle.kts`, `android/settings.gradle.kts`, `android/app/build.gradle.kts`, `android/gradle/wrapper/gradle-wrapper.properties`).

### Key Gradle tasks & properties
- **Standard debug build**:
  ```bash
  cd android && ./gradlew assemblePlayDebug
  ```
- **JVM unit tests** (no Android device or emulator required):
  ```bash
  cd android && ./gradlew testDebugUnitTest
  ```
- **Automatic `preBuild` native staging hooks** in `android/app/build.gradle.kts`:
  - `stageAudioDaemon`: runs `scripts/build-audio-relay.sh` and `scripts/build-rs.sh` for `native/lodos-audio` (`--features android`), copying outputs to `liblodos_audio.so` and `liblodos_audio_relay.so` under `<android>/app/src/main/jniLibs/arm64-v8a/`.
  - `stageImeClient`: runs `scripts/build-lodos-ime.sh` (`aarch64`), staging `liblodos_ime.so`.
  - `stageTermuxJni`: runs `scripts/build-termux-jni.sh`, rebuilding 16 KB-aligned `libtermux.so` from pinned `termux-app` (`6e2689f55295fa444be8ac8592c527c2c5ef3253`).
  - `stageTurnip`: copies `<repo>/build/turnip/libvulkan_freedreno.so` if already built (logs a warning and continues if absent).
- **Opt-in bundled PanVK driver**:
  ```bash
  cd android && ./gradlew assemblePlayDebug -Plodos.panvkDir=/path/to/panvk-dir
  ```
  Requires `libvulkan_panfrost.so` and one `*icd*.json` in that directory; `stagePanvkAssets` embeds them with a SHA-256 `manifest.txt` into APK assets (`panvk/`).
- **16 KB page-size flags**: `android/app/build.gradle.kts` passes `-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384` to CMake (`android/app/src/main/cpp/CMakeLists.txt`).

---

## Native libraries

All Android native executables and shared libraries are staged as `lib*.so` into `<repo>/android/app/src/main/jniLibs/arm64-v8a/` by `scripts/stage-jnilibs.sh` so Android extracts them into `applicationInfo.nativeLibraryDir`.

| Script | Inputs / Source | Output path (under `<repo>/build/`) | Approximate time / notes |
| :--- | :--- | :--- | :--- |
| `scripts/build-proot.sh` | termux/proot (`c0b2d098`) + `talloc-2.4.2` + `scripts/proot/talloc-config.h` | `<repo>/build/proot/arm64/libproot.so`, `libproot-loader.so` | ~1–2 min; clones `proot` + downloads `talloc` on first run |
| `scripts/build-proot-pc.sh` | Same `proot` + `talloc-2.4.2` (static x86_64 host binary) | `<repo>/build/proot/x86_64/proot` | ~1 min; required for PC guest/cross builds |
| `scripts/build-xkbcommon.sh` | `libxkbcommon` (`xkbcommon-1.11.0`), `scripts/cross/android-arm64.ini` | `<repo>/build/xkbcommon/arm64/lib/libxkbcommon.a` | ~30 s; static dep for `lodos-wl` (`XKB_CONFIG_ROOT` env) |
| `scripts/build-shm-fill.sh` | `native/lodos-wl/test/shm_fill.c` | `<repo>/build/lodos-wl/arm64/shm_fill` | <5 s; Android `wl_shm` test client (`libshmfill.so`) |
| `scripts/build-termux-jni.sh` | `termux-app` (`6e2689f5`) `termux.c` | `<android>/.../jniLibs/arm64-v8a/libtermux.so` | ~15 s; 16 KB ELF segment alignment |
| `scripts/stage-jnilibs.sh` | Builds `lodos-rootfs`, `lodos-audio`, `lodos-audio-relay`, `lodos-ime`, `lodos-init`, `native/elogind-shim/elogind_shim.c` + copies prebuilt `proot`/`lodos-wl`/`shm_fill` | `<android>/.../jniLibs/arm64-v8a/lib*.so` | ~2–4 min cold; stages 12 `lib*.so` files |

### Cross-compilation configs & helper scripts
- `scripts/cross/android-arm64.ini`: Meson cross file targeting `aarch64-linux-android29-clang` (used by `scripts/build-xkbcommon.sh`, `scripts/build-vk-layer.sh`, `scripts/build-turnip-android.sh`).
- `scripts/cross/aarch64-linux-gnu.ini`: Meson cross file targeting `aarch64-linux-gnu-gcc` inside `pc-rootfs` (used by `scripts/build-turnip-glibc.sh`, `scripts/build-panvk-jim-glibc.sh`, `scripts/build-panvk-kbase-glibc.sh`).
- `scripts/cross/vk-layer.map`: Linker version script restricting `libvulkan_lodos_mali.so` exports to `vk_icd*`.
- `scripts/make-driver-index.py`: Generates driver index JSON metadata for packaged GPU driver releases.
- `scripts/check-patches.sh` & `scripts/check-patch-docs.py`: Validate patch documentation under `patches/` and `UPSTREAM.md`.

### `vk-bridge` and `lodos-fg` CMake / host builds
- **`native/vk-bridge/`**:
  - `native/vk-bridge/build-transport.sh`: builds and runs `transport_test` on host (`gcc`) and Android (`aarch64-linux-android29-clang` via `adb`).
  - `native/vk-bridge/build-host.sh` and `native/vk-bridge/build-e2e.sh`: generate code from `<repo>/third_party/src/Vulkan-Headers/registry/vk.xml` via `native/vk-bridge/gen/gen.py` and `native/vk-bridge/gen/rpcgen.py`, then compile host/device fixtures.
- **`native/lodos-fg/`**:
  - Pure-PC CMake build (`native/lodos-fg/CMakeLists.txt`, requires Vulkan headers/loader, `libpng`, `glslangValidator`, Python 3):
    ```bash
    cmake -S native/lodos-fg -B build/lodos-fg -DCMAKE_BUILD_TYPE=Release
    cmake --build build/lodos-fg
    ```
  - Produces `liblodos_fg.so`, `lodos_fg.json`, and test binaries (`fsr1_offscreen`, `present_headless`).

---

## Rust components

Every Rust crate lives under `native/` with a committed `Cargo.lock`:

| Crate | Android build script | Target / Flags | Output binary or `.so` |
| :--- | :--- | :--- | :--- |
| `native/lodos-wl` | `scripts/build-rs.sh` (`native/lodos-wl`) | `aarch64-linux-android` API 29 (`cargo ndk`) | `liblodos_wl.so`, `lodos-wl` |
| `native/lodos-rootfs` | `scripts/build-rs.sh` (`native/lodos-rootfs --features jni`) | `aarch64-linux-android` API 29 | `liblodos_rootfs.so` (~800 KB) |
| `native/lodos-audio` | `scripts/build-rs.sh` (`native/lodos-audio --features android`) | `aarch64-linux-android` API 29 | `lodos-audio` (`liblodos_audio.so`) |
| `native/lodos-audio-relay` | `scripts/build-audio-relay.sh` | `x86_64` & `aarch64-unknown-linux-musl` (`+crt-static`) | `build/audio-relay/<arch>/lodos-audio-relay` |
| `native/lodos-init` | `scripts/build-init.sh` (`<x86_64|aarch64>`) | `*-unknown-linux-musl` (`+crt-static`, `rust-lld`) | `build/init/<arch>/{lodos-init,systemctl}` |
| `native/lodos-ime` | `scripts/build-lodos-ime.sh` (`<x86_64|aarch64>`) | `*-unknown-linux-musl` (`--locked --features wl`) | `build/lodos-ime/<arch>/lodos-ime` |
| `native/hello-rs` | `scripts/build-rs.sh` (`native/hello-rs`) | `aarch64-linux-android` API 29 | `hello-rs` (toolchain smoke test) |

Host unit tests for all Rust crates run via:

```bash
bash scripts/ci-native.sh
```

Note: `native/lodos-wl` headless tests require `libxkbcommon-dev` and `--features headless`.

---

## Guest rootfs

LodOS uses a minimal Debian 13 (`trixie`) rootfs:

- **Fetch tarball**:
  ```bash
  bash scripts/fetch-rootfs.sh arm64   # or amd64 for PC guest
  ```
  - Downloads `debian-trixie-<arch>.tar.xz` from `images.linuxcontainers.org` (with Docker Hub `debian:trixie` fallback), verifies SHA-256, and writes `<repo>/build/rootfs/debian-trixie-<arch>.{tar.xz,sha256}` (~80–120 MB compressed, ~1–2 min).
  - Supports `ARCH=arm64|amd64` and `FORCE=1`.
- **Create APK release archive + manifest**:
  - `scripts/make-rootfs-release.sh` prepares rootfs release tarballs and manifests matching `android/app/src/main/assets/rootfs-manifest.json`.
- **PC guest rootfs** (used for headless testing and arm64 Mesa cross-builds):
  ```bash
  bash scripts/pc-guest.sh setup
  ```
- **systemctl shim** (T285/T295): non-systemd guests get `/usr/local/bin/systemctl` from `scripts/install-systemctl-shim.sh <rootfs-dir>` (vendored `docker-systemctl-replacement` `systemctl3.py`, needs `python3` in the guest). It is installed by `scripts/pc-guest.sh setup` (host rootfs) and by `scripts/guest-setup.sh` (pushed to the phone rootfs, skipped when the sha matches). `scripts/make-rootfs-release.sh` does not install it: the base Debian tarball has no `python3`, so the shim is added at guest setup or first run. Test: `bash scripts/selftest-systemctl-shim.sh`.
- **Phone `adb` spike rootfs & setup** (non-APK testing under `/data/local/tmp/lodos`):
  - `scripts/phone-rootfs.sh`: pushes and unpacks the rootfs on the device.
  - `scripts/guest-setup.sh`: configures `apt`/`dpkg` for `proot` (`APT::Sandbox::User "root"`, `force-unsafe-io`, Android `aid_inet` groups, DNS, `policy-rc.d`) and installs `PKGS` (default: `dbus procps python3-minimal libpython3-stdlib`).
  - `scripts/guest-init.sh`: replaces `systemd-sysv` with `sysvinit-core`, `elogind`, `libpam-elogind`, `dbus-x11` and configures fake `/sys/fs/cgroup`.
  - `scripts/guest-phosh.sh`: installs `phosh`, `phoc`, `squeekboard`, `gnome-session-bin`, `gnome-settings-daemon-common`, `wayland-utils`.
  - `scripts/guest-box64.sh`: installs/builds `box64` and extracts `hello:amd64` / `bash:amd64` into `/opt/x64root`.
  - `scripts/fetch-hangover.sh` + `scripts/guest-hangover-dxvk.sh`: fetches Hangover `11.16` Debian 13 arm64 archive (~100–200 MB, requires `gh` + `curl`) and stages DXVK `2.7.1` / optional `VKD3D=1` into a Wine prefix.

---

## GPU drivers (Turnip, PanVK-kbase)

Mesa driver builds are cross-compiled inside `<repo>/build/pc-rootfs` (run `scripts/pc-guest.sh setup` first) or directly with Android NDK. Expect **10–25 minutes** and several gigabytes under `<repo>/third_party/src/` and `<repo>/build/` on first build.

### Adreno Turnip (KGSL)
- **Guest glibc build** (primary Adreno path, opens `/dev/kgsl-3d0` inside `proot`):
  ```bash
  bash scripts/build-turnip-glibc.sh
  ```
  - Clones Mesa `mesa-26.2.5` (`ddaf85e3`), applies `patches/mesa-turnip/0001-export-android-icd-symbols.patch`, cross-compiles inside `pc-rootfs` using `scripts/cross/aarch64-linux-gnu.ini`.
- **Android Bionic build** (host/NDK testing):
  ```bash
  bash scripts/build-turnip-android.sh
  ```
  - Output: `<repo>/build/turnip/libvulkan_freedreno.so` (automatically picked up by Gradle `stageTurnip` if present).

### Mali PanVK-kbase (`/dev/mali0`)
- **JimVulkan MIT tree (recommended shippable candidate for Mali-G720/CSF)**:
  ```bash
  bash scripts/build-panvk-jim-glibc.sh
  ```
  - Clones JimVulkan/mali-panvk (`58f2c558`), builds native `mesa_clc` + cross-builds arm64 glibc PanVK -> `<repo>/build/panvk-jim-glibc/libvulkan_panfrost.so` (~23 MB) + `panfrost_icd.aarch64.json`.
  - Package for distribution/import: `bash scripts/package-gpu-driver.sh` -> `<repo>/build/dist/panvk-g7xx-<sha>.tar.gz`.
- **Zenithblue series (LOCAL-ONLY, do not ship in APK)**:
  ```bash
  bash scripts/build-panvk-kbase-glibc.sh
  ```
  - Applies zenithblue-oss/panvk-kbase-android (`cf70e02b`) onto Mesa `5a07217f` (`patches/panvk-kbase/README.md`). Controlled by `LODOS_KBASE_SRC=zenithblue|none`.

### Mali `bionic-vulkan-wrapper` (`vk-bridge` host layer) & PC Zink
- `scripts/build-vk-layer.sh`: builds leegao/SPIRV-Tools + leegao/bionic-vulkan-wrapper (`3abf4870`) with `patches/bionic-vulkan-wrapper/` (`0001` & `0002`) -> `<repo>/build/vk-layer/arm64/libvulkan_lodos_mali.so` (BCn compute decode).
- `scripts/build-mesa-pc.sh`: builds x86_64 Mesa `26.2.5` Zink with `patches/mesa/0001-egl-wayland-zink-kopper-without-render-node.patch`.

---

## Running on a device

1. Enable **USB debugging** on your arm64 Android 10+ device and verify connection:
   ```bash
   adb devices
   export ANDROID_SERIAL=<your-device-serial>
   ```
2. Install the debug APK:
   ```bash
   adb install -r android/app/build/outputs/apk/play/debug/app-play-debug.apk
   ```
   *(First-time installation on Xiaomi/HyperOS devices may require manual confirmation on the phone screen.)*
3. For standalone `adb` shell-uid spikes (without APK UI):
   - Push rootfs: `bash scripts/phone-rootfs.sh`
   - Configure `apt`/guest base: `bash scripts/guest-setup.sh`
   - Configure init + `elogind`: `bash scripts/guest-init.sh`
   - Install `phosh` stack: `bash scripts/guest-phosh.sh`
   - Run guest commands: `bash scripts/phone-run.sh 'cat /etc/debian_version'`
   - Launch desktop test: `bash scripts/phone-desktop.sh`
   - Test PanVK-kbase on phone: `bash scripts/phone-guest-panvk.sh`
   - Test audio / input on phone: `bash scripts/phone-audio-test.sh` and `bash scripts/phone-input-test.sh`
   - Test Adreno Turnip / Zink on tablet: `bash scripts/tablet-guest-turnip.sh`, `bash scripts/tablet-guest-zink.sh`, `bash scripts/tablet-phosh-gpu.sh`

4. For PC headless desktop verification (no phone/tablet needed):
   - Set up PC guest: `bash scripts/pc-guest.sh setup`
   - Launch nested `phosh`: `bash scripts/pc-desktop.sh phosh`
   - Test GLES/GPU nested `phoc`/`phosh`: `bash scripts/pc-phoc-gles.sh` and `bash scripts/pc-phosh-gpu.sh`

---

## Troubleshooting

- **`NDK clang aarch64-linux-android29-clang not in PATH`**: Verify `ANDROID_NDK` points to NDK r30 (`30.0.16248370`) and includes `<ndk>/toolchains/llvm/prebuilt/linux-x86_64/bin` in `PATH`.
- **Gradle fails on missing `liblodos_audio.so` or `liblodos_ime.so`**: Ensure `rustup` has `aarch64-linux-android` and `aarch64-unknown-linux-musl` targets installed (`rustup target add ...`) and `cargo-ndk` is in `PATH`.
- **`python3 -c 'import mako, yaml'` fails in `scripts/build-vk-layer.sh`**: Install `python3-mako` and `python3-yaml` via your distro package manager (or user pip).
- **`PC rootfs missing` during Turnip/PanVK builds**: Run `bash scripts/pc-guest.sh setup` before running `scripts/build-turnip-glibc.sh`, `scripts/build-panvk-jim-glibc.sh`, or `scripts/build-panvk-kbase-glibc.sh`.
- **HyperOS / Android 12+ kills `proot` background processes**: Complete the onboarding checks (`OnboardingActivity` battery optimization exemption + developer options phantom-process monitor guidance).
- **`scripts/selftest.sh` reports `[SKIP] ci-native`**: `cargo` is not installed on the current host; install Rust (`rustup`) to run host crate tests.
