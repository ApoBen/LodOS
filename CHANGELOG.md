# Changelog

All notable changes to LodOS are documented in this file.

Format loosely follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions prior to the first tagged APK live under `[Unreleased]`.

## [0.1.0-pre-alpha]

First public pre-alpha build. Release notes: [docs/release-notes/0.1.0-pre-alpha.md](docs/release-notes/0.1.0-pre-alpha.md).

### Works
- Rootless Debian 13 desktop (Phosh touch UI) inside the single LodOS APK, no root and no Termux/VNC.
- Steam via GameNative: QR/password login, Steam-mobile style library, downloads, in-game Steam overlay with friends/achievements.
- Website with Vanilla OS-style sections, generic requirements, Steam overview, and bilingual (TR/EN) content.
- Security hardening: screencap privacy guard prevents unauthorized captures.

### In progress
- Flatpak/Bazaar app store (T462): install and update Flathub apps, not sandboxed yet.
- Steam Workshop mods (T619): planned, not working.

### Known issues
- Pre-alpha: expect crashes, data loss risk and incomplete settings.
- VAC and anti-cheat protected games are not supported.
- Steam game installs can be slow; some games stall at "press a key".
- Only the devices marked as tested in [docs/DEVICES.md](docs/DEVICES.md) have been verified.

### Supported devices
- See [docs/DEVICES.md](docs/DEVICES.md). Requires arm64 and Android 10 or newer.

## [Unreleased] - alpha

### 2024-12-07..2024-12-08

#### Added
- Website at https://apoben.github.io/LodOS/ with Vanilla OS-style sections, generic requirements, Steam overview, and bilingual (TR/EN) content.
- Security hardening: screencap privacy guard prevents unauthorized captures.
- lodos-wl SHM copy fix for zero-copy GPU presentation (T022, T028).
- Steam via GameNative: QR/password login, Steam-mobile style library, downloads, in-game Steam overlay with friends/achievements.

#### Fixed
- Fix PC self-test suite: `sudo-shim-tests` now pass on CI by waiting for SIGINT handler to change on background jobs (T628).

### Added

#### Desktop
- Website at https://apoben.github.io/LodOS/ with Vanilla OS-style sections, generic requirements, Steam overview, and bilingual (TR/EN) content.
- Security hardening: screencap privacy guard prevents unauthorized captures.
- lodos-wl SHM copy fix for zero-copy GPU presentation (T022, T028).
- Steam via GameNative: QR/password login, Steam-mobile style library, downloads, in-game Steam overlay with friends/achievements.

#### GPU
- Survey Mali GPU bridge architecture (`S1`), IPC codegen, and `bionic-vulkan-wrapper` reuse path (T003).
- Probe Mali-G720 vendor Vulkan capabilities (`tools/vkprobe`) documenting missing BCn, robustness2, clip/cull, and multi-viewport features (T004).
- Build `bionic-vulkan-wrapper` with NDK r30 (`scripts/build-vk-layer.sh`) and GPU BC1 decode support (T010).
- Implement `native/vk-bridge` Khronos `vk.xml` code generator v0 for Vulkan IPC marshalling (T012).
- Add memfd SPSC ring buffer and `SCM_RIGHTS` SEQPACKET transport layer for `vk-bridge` (T015).
- Implement end-to-end `rpcgen` handle table and Mali e2e bridge roundtrip inside `proot` glibc client (T018, T019).
- Add guest glibc Vulkan ICD (`libvulkan_lodos.so`) reporting `Mali-G720` via `vulkaninfo` (T023).
- Execute guest compute and triangle workloads through `vk-bridge` on phone hardware and Intel Arc host (T027, T029, T032).
- Expand `vk-bridge` ICD coverage (`264+` commands, `external_memory_fd`, `sync_fd` semaphores, `*2` entrypoints) for Zink OpenGL 4.6 rendering (T035, T041, T063, T118).
- Batch `vkCmd*` recordings per command buffer in `vk-bridge` with `VKB_NO_BATCH` fallback and adaptive ring spin (T058, T127).
- Evaluate Venus/virglrenderer and in-process Bionic wrapper alternatives, confirming IPC bridge and direct Mesa paths (`D23`) (T055, T056).
- Implement `native/lodos-fg` Vulkan layer with FSR1 `EASU` + `RCAS` spatial upscaling and `LODOS_FG_OUTPUT` proxy swapchain scaling (T068, T069, T071, T078).
- Add `lodos-fg` absolute cadence FPS cap, GPU timing stats (`LODOS_FG_STATS`), CMake install target, and frame insertion/midpoint interpolation modes 1–4 (T098, T099, T101, T105, T106, T109, T112, T130).
- Add CPU and GPU optical-flow block-matcher + pyramid pipeline and `FRAMEGEN=5` motion-compensated frame generation in `native/lodos-fg` (T080, T081, T083, T085, T086, T104, T122, T123).
- Cross-compile Adreno KGSL Mesa Turnip drivers for Android Bionic (`scripts/build-turnip-android.sh`) and guest glibc (`scripts/build-turnip-glibc.sh`) (T131, T143).
- Verify Turnip Vulkan 1.4 compute and Zink GLES `glesprobe` (`1077 fps`) plus `glmark2` (`201`) on Galaxy Tab S9 Ultra Adreno 740 (T137, T141, T144, T151, T161, T162, T170).
- Verify ARM Mali `/dev/mali0` PanVK-kbase builds (`scripts/build-panvk-kbase-glibc.sh` and MIT JimVulkan `scripts/build-panvk-jim-glibc.sh`) rootless on POCO X7 Pro Mali-G720 MC7 with Zink GLES (T171, T177, T181, T184, T189).
- Add reproducible GPU driver tarball packager (`scripts/package-gpu-driver.sh`) and `drivers-index.json` generator (`scripts/make-driver-index.py`) (T205, T208).
- Analyze PanVK `PAN_ARCH=12` feature gaps against DXVK 2.7.1 / vkd3d-proton 3.1 (`docs/research/panvk-dxvk-gap.md`, `panvk-features-g720.json`) and chart upstream closing plans (`docs/research/panvk-missing-features-plan.md`) (T219, T227).

#### Display
- Launch `native/lodos-wl` Rust/Smithay Wayland host on Android and bind `DisplayActivity` `SurfaceView` via JNI `wl_shm` copy (T013, T022, T028).
- Add `native/lodos-wl` headless RGBA framebuffer backend, PPM dumps (`SIGUSR1`), and `phoc`/`phosh` nested lockscreen capture on PC and phone (T034, T037, T038, T043).
- Implement guest-side WSI `wl_shm` swapchain readback presentation in `vk-bridge` (`vkcube` and Zink `eglgears`) (T047, T051).
- Patch Mesa Kopper/Zink Wayland EGL path (`patches/mesa/`) to initialize without requiring `/dev/dri` render nodes (T067).
- Patch `wlroots` (`patches/wlroots/`) for render-node-free surfaceless GLES2 + `glReadPixels` SHM readback (`LODOS_WLR_NODRM`), full aarch64 ABI exports, and layer-shell handling (T089, T090, T096, T097, T165).
- Verify hardware-accelerated nested `phoc` and Phosh sessions on Adreno 740 Turnip + Zink (`docs/screens/T192-tablet-phosh-gpu.png`) (T186, T192).
- Add `tools/ahbprobe` and `ahb_import.rs` (`EGLImage` + `GL_TEXTURE_EXTERNAL_OES`) zero-copy AHB import verified on Tab S9 Ultra (T009, T173, T178).
- Design Option C zero-copy WSI AHB export architecture (`docs/design/wsi-ahb-export.md`) and implement mirrored Rust `ahb_proto.rs` + C `ahb_wsi_proto.[ch]` `SOCK_SEQPACKET` / `SCM_RIGHTS` protocols with shared golden vectors (`tests/fixtures/ahb-wsi/`) (T220, T226, T228, T229).

#### Input
- Add `lodos-wl` headless control socket (`ctl.rs`) and `tools/wlctl.py` for automated touch swipe, tap, and key injection in Phosh (T042).
- Wire `DisplayActivity` multi-touch (`TouchMapper.kt`) and hardware keyboard events through JNI to `lodos-wl` `wl_seat` and verify on phone (T066, T094).
- Add `squeekboard` Wayland on-screen keyboard unit with automatic focus popup and Turkish/US XKB layouts in Phosh (T147).
- Implement two-way Android IME bridge (`native/lodos-ime` `zwp_input_method_v2` client, `ImeSession.kt`, `ImeSocketServer.kt`, `LodosInputEditor.kt`) with Unicode (`ğşıİ`) commit and UTF-16 deletion (T148, T152, T153, T154, T155, T156, T157, T158, T159, T160).

#### Audio
- Build `native/lodos-audio` Rust audio daemon with WAV host test backend and Android AAudio `LowLatency` backend wired to `GuestSessionService` (T049, T054).
- Replace `socat` stopgap with static musl `native/lodos-audio-relay` (`scripts/build-audio-relay.sh`) and verify AAudio PCM playback on phone (T059, T061, T087).

#### Guest
- Cross-compile Termux `proot` + static `talloc` for Android (`libproot.so`, `libproot-loader.so`) and static x86_64 `proot` for PC testing (T006, T036).
- Add Debian 13 (`trixie`) arm64/amd64 downloaders (`scripts/fetch-rootfs.sh`), apt/proot setup scripts, and deterministic full/lite rootfs packer (`scripts/make-rootfs-release.sh`, 76.5 MB lite vs 138.7 MB full) (T005, T007, T011, T077, T100).
- Build `native/lodos-rootfs` JNI extractor supporting `.tar.gz`, `.tar.xz`, and `.tar.zst` with traversal guards (1.95 s cold extract vs 199 s shell tar) (T020, T026, T033).
- Implement static musl `native/lodos-init` PID 1 supervisor, `systemctl` shim, `elogind_shim.c`, and `unix2abstract.c` for systemd-free `dbus`, `elogind`, `phoc`, and `phosh` sessions (T016, T021, T031, T039, T045, T050).
- Verify Xwayland X11 application launch (`xterm`) under nested `phoc` and benchmark `tawcroot` (`patches/tawc/`) (T065, T176, T179).
- Integrate Box64 `0.3.4` ARM64 dynarec (`scripts/guest-box64.sh`), Hangover ARM64EC Wine + FEX fetcher (`scripts/fetch-hangover.sh`), DXVK 2.7.1 / vkd3d-proton 3.1 stagers (`scripts/guest-hangover-dxvk.sh`), and `data/compat/presets.json` (T024, T075, T076, T194, T195, T197, T199, T203).

#### App
- Establish Android Gradle project (`org.lodos.app`) with NDK r30, CMake 4.1.2, 16 KB ELF segment alignment across all native libraries, and `LaunchRouter` routing (T001, T002, T088, T140).
- Build `SetupActivity` wizard with `HttpRootfsRepo` HTTP Range resume, SHA-256 verification, pre-download `RootfsSpace` check, error retry UI, and lite manifest selection (T030, T060, T079, T102, T108).
- Add `OnboardingActivity` checks (`OnboardingChecks.kt`) for Android 12+ phantom process killer, battery optimization exemptions, OEM autostart, and opt-in `/sdcard` access (`StorageAccess.kt`) (T064, T072).
- Implement `GuestSessionService`, `SessionController`, `GuestLaunch`, `DesktopLaunchPlan`, and Start/Stop notification UI (T046, T048, T052, T074, T110).
- Add dedicated `"Linux Terminal"` launcher entry (`TerminalActivity`) bundling rebuilt 16 KB-aligned `libtermux.so` PTY support (T057).
- Add hardware classifier (`DeviceClass.kt`), `CompositorIni`, `LiteMode` auto/manual profiles, and `SettingsActivity` persistence for UI, GPU, keyboard, and `lodos-fg` flags (T044, T053, T070, T132, T138).
- Implement per-game profile editor (`GameProfilesActivity`), `GameLaunch` / `WinePrefixPlan` environment generation, `ThermalFpsGovernor`, `FpsAutoController`, and SAF/bundled GPU driver installers (T082, T084, T121, T124, T126, T129, T133, T135, T145, T183, T185, T190, T193, T198, T201).
- Add `BugReportCollector` and `Redactor` stripping emails, `/sdcard` paths, device identifiers, and non-loopback IPv4 addresses with rotated daemon logs (T040, T092, T113, T114, T117, T204, T207).

#### Tooling
- Add pure-PC self-test harness (`scripts/selftest.sh`), native Rust workspace test script (`scripts/ci-native.sh`), and GitHub Actions workflows (`.github/workflows/ci.yml`, `.github/workflows/pages.yml`) (T149, T213, T224).
- Add `tools/license-audit.py`, `scripts/check-patches.sh`, and `scripts/check-patch-docs.py` for SPDX and upstream patch provenance enforcement (T107, T210, T212).
- Add `tools/pe-chpe.py` ARM64EC PE classifier and `tools/vk-gap.py` Vulkan capability gap analyzer for DXVK/vkd3d-proton requirements (T200, T206).
- Add `scripts/collect-device-info.sh` privacy-filtered `adb` collector, `tools/device-report.py` verdict/Markdown generator, synthetic fixtures, and unit tests (T223).

#### Docs
- Author technical architecture (`docs/ARCHITECTURE.md`), build guide (`docs/BUILDING.md`), contributor guidelines (`CONTRIBUTING.md`), self-test guide (`docs/SELFTEST.md`), and license audit report (`docs/LICENSE-AUDIT.md`) (T211, T212, T217).
- Add research notes covering S4 Wine (`docs/research/S4-wine.md`), PanVK kbase licensing (`docs/research/kbase-license.md`), zero-copy display (`docs/research/zero-copy-display-labwc.md`), and Mali AHB/CLC (`docs/research/mali-ahb-import.md`) (T062, T172, T174, T180, T182, T188).
- Add Turkish `README.tr.md`, hardware compatibility matrix (`docs/DEVICES.md`), EN+TR FAQs (`docs/FAQ.md`, `docs/FAQ.tr.md`), static EN+TR website (`docs/site/`), and alpha release checklist (`docs/RELEASE.md`) (T218, T222, T223, T224, T225).

### Changed
- Restrict `libvulkan_lodos_mali.so` exports via linker version script (`vk_icd*` only) and remove non-NDK `libcutils` dependency (T014).
- Switch primary Mali acceleration target from `vk-bridge` IPC to direct guest glibc PanVK-kbase (`D30`, `D32`), keeping `vk-bridge` as fallback (T171, T182, T184).
- Switch primary Windows compatibility runtime (`D33`) to Hangover ARM64EC + FEX (`HODLL64=libarm64ecfex.dll`) with Box64 WoW64 fallback (T194, T197, T198).
- Gate bundled PanVK driver inclusion (`-Plodos.panvkDir`) as build opt-in pending kbase header copyright confirmation and replace unconditional 22 MB copies with SHA-256 manifest checks (T188, T190, T193).
- Add `SPDX-License-Identifier: GPL-3.0-or-later` headers across all project-authored source, build, and script files (T216).

### Fixed
- Fix `vk-bridge` `icd_apply_desc_template` parameter ordering (`set`, `template`) causing black sampled textures in Zink (`R55`) and `phoc` crashes (T111, T115, T150).
- Fix `wlroots` `NODRM` `glReadPixels` vertical flip (`y-flip`) on PC and Adreno tablet GPU compositors (T164, T191).
- Fix `DisplayActivity` driver import state loss across configuration/rotation changes via `onSaveInstanceState` (T187).
- Fix duplicate `BugReportFileProvider` and collector classes by consolidating `bugreport/` package (T207).
- Fix `tawcroot` `getcwd()` failure when guest working directory is `/` (`patches/tawc/`) and eliminate `BOX64_LOG` wide-stdout breakage (T024, T179).
- Fix locale-sensitive regex and shell test failures by enforcing `LC_ALL=C` and removing `bc` / `SIGPIPE` pipeline assumptions (T012, T100, T160).
- Fix PC self-test suite: `sudo-shim-tests` now pass on CI by waiting for SIGINT handler to change on background jobs (T628).
