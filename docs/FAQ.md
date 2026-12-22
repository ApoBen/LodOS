# Frequently Asked Questions (FAQ)

> [Türkçe SSS (FAQ.tr.md)](FAQ.tr.md) | [Troubleshooting (TROUBLESHOOTING.md)](TROUBLESHOOTING.md) | [Supported Devices](DEVICES.md)

All answers below reflect the current state of the LodOS codebase and verified test notes in this repository.

---

## General & Availability

### Does LodOS require root access?

No. LodOS is designed from the ground up to run **without root** on stock Android devices. The Debian 13 (`trixie`) desktop runs under `tawcroot`, package installs run under `proot`, and the display is its own in-process Wayland server (`native/lodos-wl`). GPU access uses unprivileged device nodes (`/dev/mali0` for PanVK-kbase or `/dev/kgsl-3d0` for Turnip) or the `vk-bridge` fallback.

### Do I need Termux, Termux:X11, or a VNC app?

No. LodOS aims to be a **single-APK** solution with no external helper apps required. It bundles its own Wayland compositor (`lodos-wl`), `proot`, `lodos-init`, `lodos-audio`, and a built-in terminal emulator activity (`TerminalActivity`, which embeds the open-source Termux terminal view library directly inside the APK). You do not need to install Termux, Termux:X11, or a VNC viewer.

### Is LodOS available on the Google Play Store, F-Droid, or GitHub Releases?

Not yet. LodOS is currently **pre-alpha** and no end-user installable APK has been published anywhere (Google Play, F-Droid, or GitHub Releases). The repository is public for open development; you can build a debug APK from source by following `docs/BUILDING.md`. F-Droid and GitHub Releases are on the roadmap once the core stack reaches a usable milestone.

### Which Linux distribution and desktop environment does LodOS use?

LodOS runs **Debian 13 (`trixie`)** for `arm64`, rootless under `tawcroot` (a `proot` fallback can be chosen in Settings).
- On **phones** (`smallestWidthDp < 600`), the default desktop is **Phosh** (a touch-friendly GNOME-based Wayland shell running on `phoc`).
- On **tablets** (`smallestWidthDp >= 600`), `android/app/src/main/java/org/lodos/app/device/DeviceClass.kt` defaults to the `gnome` UI profile, and users can override between `mobile` and `gnome`.
- For shell-only workflows, LodOS also includes a separate **Linux Terminal** launcher icon (`TerminalActivity`) that opens a console without starting the graphical desktop.

### Can I try LodOS on a Linux PC without an Android phone?

Yes. You can bootstrap a rootless x86_64 Debian 13 guest and run Phosh headlessly on `lodos-wl` on a regular Linux computer using `scripts/pc-guest.sh` and `scripts/pc-desktop.sh` (see `docs/research/S2-pc-desktop.md`). There is also a pure-PC self-test suite (`bash scripts/selftest.sh`, documented in `docs/SELFTEST.md`) that needs no phone, GPU, or network.

---

## Devices, Requirements & Performance

### Will LodOS run on my phone or tablet?

Check the verified hardware table and GPU family outlook in `docs/DEVICES.md`. So far, hardware testing in this repo covers:
- **POCO X7 Pro** (Dimensity 8400, Mali-G720 MC7) — **partial** (PanVK-kbase + Zink + Phosh bring-up).
- **Samsung Galaxy Tab S9 Ultra** (Snapdragon 8 Gen 2, Adreno 740) — **partial** (Turnip + Zink + Phoc/Phosh GPU bring-up).
- **Adreno 6xx/7xx** and **Mali Valhall/5th-gen CSF** devices are the primary targets; **Mali Bifrost** is untested; **PowerVR** and **Samsung Xclipse (RDNA)** are currently unsupported (`Gpu.OTHER` / CPU fallback only).

### What Android version and CPU architecture are required?

- **Android 10 or newer** (`minSdk = 29`, `targetSdk = 28` in `android/app/build.gradle.kts`).
- **64-bit ARM (`arm64-v8a`) only.** 32-bit ARM phones (`armeabi-v7a`) and Android x86/x86_64 devices are not supported.
- Native Android binaries are built with 16 KB ELF page alignment flags, but only 4 KB page-size Android devices have been tested on hardware so far.

### How much RAM and storage do I need?

- **RAM:** 4–6 GB works in automatic **Lite mode** (`<= 6144 MB` triggers `Tier.LOW` in `android/app/src/main/java/org/lodos/app/lite/LiteMode.kt`: animations off, 30 fps cap, `0.75` scale, minimal rootfs). **8 GB** (`Tier.MID`, 60 fps) is recommended for everyday desktop use, and **12 GB+** (`Tier.HIGH`, 120 fps) for heavier apps or x86_64 emulation.
- **Storage:** Measured compressed arm64 rootfs archives are ~76.5 MB (lite) or ~138.7 MB (full) (`docs/research/P1-rootfs-release.md`), and `android/app/src/main/java/org/lodos/app/setup/RootfsSpace.kt` reserves 4x the archive size for extraction. Including Phosh and Linux apps, plan for **2–4 GB** of free internal storage (more for games).

### How does LodOS affect battery life, and why might Android kill my Linux session?

Running a Linux desktop and GPU compositor uses more battery than normal Android apps, though LodOS tries to avoid idle wakeups (for example, PulseAudio `module-suspend-on-idle` stops audio writes when silent, `LiteMode` caps FPS on low-end devices, and `ThermalFpsGovernor.kt` / `FpsAutoController.kt` support thermal FPS throttling).

On **Android 12+ (API 31+)**, Android's **phantom process killer** aggressively terminates apps that spawn many background child processes (like a Linux session). OEM battery savers (especially on Xiaomi, POCO, and Redmi devices) can also kill `GuestSessionService`. LodOS's onboarding screen (`android/app/src/main/java/org/lodos/app/onboarding/OnboardingChecks.kt`) guides you through:
1. Disabling child-process restrictions in **Developer Options** (Android 14+ has a dedicated toggle; Android 12–13 may need an ADB command).
2. Exempting LodOS from **Battery Optimization**.
3. Allowing background / autostart permissions on Xiaomi-family ROMs.

---

## Graphics, Gaming & Apps

### Can LodOS run PC and Windows games (Steam, Wine, Box64, DXVK)?

**Partly: Windows games run, and compatibility varies by game.** Current state:
- **Windows games:** run via Wine + FEX / Box64 + DXVK through the vendored GameNative/Winlator path (`android/winlator/`), launched from the LodOS Game Center with a virtual gamepad.
- **Steam:** sign-in, library and game download work. Per-game results are in `docs/compat.md`.
- **Linux x86_64 binaries via Box64:** Verified on POCO X7 Pro (`docs/research/S4-box64.md`, Debian `box64` 0.3.4 with ARM64 dynarec). Running full x86_64 Linux games like Stardew Valley under `proot` + Box64 + Zink is researched (`docs/research/stardew-box64.md`) but not yet end-to-end verified.
- **DXVK & vkd3d-proton on the PanVK (Mali-G720) driver:** `docs/research/panvk-dxvk-gap.md` shows PanVK on Mali-G720 is still missing 6 required features for DXVK 2.7.1 (including `robustBufferAccess2`, `robustImageAccess2`, `nullDescriptor`, `geometryShader`, `shaderClipDistance`, and `depthBiasClamp`), plus BC1–BC7 texture support on the vendor ICD (`docs/research/mali-g720-vk.md`). Adreno/Turnip has broader Vulkan feature coverage, though gaming on Tab S9 Ultra is not yet verified.


### Why does LodOS use PanVK-kbase and Turnip instead of only Android's stock GPU driver?

Android's vendor Vulkan drivers are compiled against **Bionic** (Android's libc), whereas the Debian 13 guest uses **glibc** — you cannot simply `dlopen` a Bionic `.so` inside a glibc process. LodOS therefore has two strategies:
1. **Direct glibc Mesa drivers (primary):** **Turnip** (`/dev/kgsl-3d0`) on Adreno and **PanVK-kbase** (`/dev/mali0`) on Mali run natively inside glibc and feed **Zink** (OpenGL/GLES over Vulkan) with no IPC bridge overhead (`docs/research/panvk-kbase.md`, `docs/research/turnip-tablet.md`).
2. **`vk-bridge` (fallback):** A client-server Vulkan bridge (`native/vk-bridge`) that forwards guest Vulkan calls to the Android host driver when a direct Mesa driver is unavailable.

### Is zero-copy GPU display already working?

Yes on the POCO X7 Pro: the compositor draws straight into Android hardware buffers (`AHardwareBuffer`) that `lodos-wl` shows without a copy. It falls back to shared memory (`wl_shm`, extra CPU copies) when the patched wlroots or the setting is missing. It has not been verified on other devices.

### Can I run X11 Linux apps as well as Wayland apps?

Yes, via **Xwayland**. Running X11 applications (`xterm`) inside nested `phoc` with `xwayland=true` has been verified on the PC desktop test suite (`docs/research/S2-pc-desktop.md`, `docs/screens/T065-xterm.png`). Native Wayland apps remain preferred for touch scaling and performance.

### Do `systemd`, Docker, Flatpak, or `binfmt_misc` work inside LodOS?

Partly. Android's sandbox gives apps no real Linux namespaces or kernel privileges, so:
- **`systemd`:** Cannot run as a real PID 1. LodOS replaces it with **`lodos-init`** (`native/lodos-init`), a lightweight init that parses standard `.service` units and boots `dbus`, `phoc`, and `phosh`.
- **Flatpak:** Apps install and start through a LodOS replacement for bubblewrap, but **they are not sandboxed**: a Flatpak app can read everything the Linux side can read. Not every app works.
- **Docker / Podman:** Do not work; they need kernel namespaces and overlayfs.
- **`binfmt_misc`:** Unavailable rootless, so top-level x86_64 commands must be invoked explicitly as `box64 <binary>` (nested x86_64 child `execve` calls are intercepted automatically by Box64, per `docs/research/S4-box64.md`).

---

## Audio, Input & Storage

### Does audio work inside the Linux desktop?

Yes, but it is new. Guest PulseAudio streams through `lodos-audio-relay` to the Android side, which plays it with **AAudio**; the whole path is verified on a PC (`scripts/pc-session-services-test.sh`), and the version that starts with the desktop session still needs a check on a phone. The microphone is off until you enable it in Settings.

### How do touch input, on-screen keyboards, and Turkish or other layouts work?

- **Touch:** `DisplayActivity` and `TouchMapper.kt` forward multi-touch events directly into `lodos-wl`'s Wayland `wl_touch` seat, so Phosh swipe gestures work natively.
- **On-screen keyboard:** LodOS supports both the guest **`squeekboard`** Wayland OSK (verified on PC with English US and Turkish `tr` layouts in `docs/research/keyboard.md`, `docs/screens/T147-osk-tr.png`) and an Android IME bridge (`lodos-ime`, `android/app/src/main/java/org/lodos/app/input/ImeSocketServer.kt`). Phone OSK end-to-end verification is still in progress.

### Can I access my Android files (`/sdcard`) from Linux?

Yes, optionally. In `android/app/src/main/java/org/lodos/app/storage/StorageAccess.kt`, shared storage access is **opt-in**: if you grant all-files access (`MANAGE_EXTERNAL_STORAGE` on Android 11+, or legacy storage permissions on Android 10), LodOS binds your Android shared storage into the Linux guest. If you do not grant it, the Linux guest stays isolated inside the app's private data directory.

### Can I open just a Linux terminal without starting the full desktop?

Yes. `android/app/src/main/AndroidManifest.xml` exposes a dedicated **Linux Terminal** launcher activity (`TerminalActivity`) so you can run Debian CLI tools, `apt`, or scripts without launching `phoc` or Phosh.

---

## Privacy, Security & Licensing

### How safe is my data? What permissions does LodOS ask for?

- **Where your data is:** Your Linux system lives inside Android's private app storage (`android:allowBackup="false"`). LodOS has no analytics or telemetry and no LodOS account.
- **Steam sign-in is optional:** if you use it, your sign-in goes to Steam, and the login token is kept in the app's private storage.
- **What does not protect you:** inside Linux, `sudo` needs no password and Flatpak apps are not sandboxed. The only real boundary is Android's app sandbox: any Linux program you run can read and change everything in LodOS, including the Steam token, and your phone storage if you granted access. Install only software you trust.
- **Permissions declared in `android/app/src/main/AndroidManifest.xml`:**
  - `INTERNET` — downloading the Debian rootfs (verified by SHA-256) and letting your Linux apps use the network.
  - `RECORD_AUDIO` — **optional**, asked only when you enable the microphone in Settings.
  - `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_SPECIAL_USE` / `FOREGROUND_SERVICE_DATA_SYNC` / `POST_NOTIFICATIONS` — keeping the Linux session and game downloads alive while you switch Android apps.
  - `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` — optional prompt to prevent Android from killing the session.
  - `MANAGE_EXTERNAL_STORAGE` (or `READ_EXTERNAL_STORAGE` and `WRITE_EXTERNAL_STORAGE` on API 29) — **optional**, only used if you enable `/sdcard` access in the guest.
- **Bug report redaction:** When you export a bug report zip from the app, `android/app/src/main/java/org/lodos/app/bugreport/Redactor.kt` automatically strips email addresses, `/sdcard` paths, device serial numbers, and non-loopback IPv4 addresses.

### What license does LodOS use, and which GPU drivers are in the APK?

LodOS is free and open-source software under **`GPL-3.0-or-later`** (`LICENSE`), and every bundled third-party component must be GPL-3.0-compatible (`THIRD_PARTY.md`, audited by `tools/license-audit.py`).

An APK contains Turnip (Adreno) and PanVK-kbase (Mali) when they were built before the APK (`docs/BUILDING.md`); a build without them still works but has no Mali GPU acceleration. The bundled PanVK comes from the `panvk-kbase` patches (`patches/panvk-kbase/README.md`). The separate JimVulkan tree is **not** shipped, because the copyright holder of one file is unclear (`docs/research/kbase-license.md`).

---

## Reporting Devices & Contributing

### How do I report test results for my phone or tablet?

Open an issue on the repository using the **Device Test Report** template in `CONTRIBUTING.md`. Include your device model, SoC/GPU, Android version/API level, 4 KB or 16 KB page size, git commit SHA (and any Gradle flags like `-Plodos.panvkDir=...`), which script or feature you tested, PASS/FAIL result, and redacted logs. Never post personal device serial numbers or unredacted personal file paths.

### How can I contribute to LodOS?

Read `CONTRIBUTING.md` for coding conventions, third-party patch rules, and SPDX license header requirements. Before opening a pull request, run the pure-PC self-tests (`bash scripts/selftest.sh`) and license audit (`python3 -I tools/license-audit.py .`), plus `bash scripts/ci-native.sh` and `cd android && ./gradlew testDebugUnitTest` when Rust or JDK toolchains are installed.
