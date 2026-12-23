[English](README.md) | [Türkçe](README.tr.md)

<p align="center"><img src="branding/lodos-mark.svg" width="120" alt="LodOS logo"></p>

<h1 align="center">LodOS</h1>

<p align="center">
  <a href="docs/screens/tablet-home.png"><img src="docs/screens/tablet-home.png" width="49%" alt="Home screen"></a>
  <a href="docs/screens/tablet-about-details.png"><img src="docs/screens/tablet-about-details.png" width="49%" alt="System details"></a>
  <a href="docs/screens/tablet-fastfetch.png"><img src="docs/screens/tablet-fastfetch.png" width="49%" alt="fastfetch in the terminal"></a>
  <a href="docs/screens/tablet-about.png"><img src="docs/screens/tablet-about.png" width="49%" alt="Settings, About"></a>
  <br><sub>LodOS on a Galaxy Tab S9 Ultra</sub>
</p>

<p align="center">
  A rootless Linux desktop for Android, designed to ship as a single APK.<br>
  Debian 13 · Wayland · Phosh · open Mali GPU drivers · x86_64 app compatibility
</p>

<p align="center">
  <img alt="Status" src="https://img.shields.io/badge/status-in%20development-orange?style=flat-square">
  <img alt="License" src="https://img.shields.io/badge/license-GPL--3.0--or--later-blue?style=flat-square">
  <img alt="Platform" src="https://img.shields.io/badge/platform-Android%2010%2B%20arm64-3DDC84?style=flat-square&logo=android&logoColor=white">
  <img alt="Guest" src="https://img.shields.io/badge/guest-Debian%2013%20trixie-A81D33?style=flat-square&logo=debian&logoColor=white">
  <img alt="Display" src="https://img.shields.io/badge/display-Wayland-FFBC00?style=flat-square&logo=wayland&logoColor=black">
  <img alt="GPU" src="https://img.shields.io/badge/GPU-Vulkan-AC162C?style=flat-square&logo=vulkan&logoColor=white">
  <img alt="Built with" src="https://img.shields.io/badge/built%20with-Rust%20%2B%20Kotlin-000000?style=flat-square&logo=rust&logoColor=white">
</p>

> **No download yet:** the first APK (0.1.0-pre-alpha) is not published. You can [build it yourself](docs/BUILDING.md). · [Draft release notes](docs/release-notes/0.1.0-pre-alpha.md)
>
> **Pre-alpha warning:** expect crashes and rough edges, Flatpak apps are not sandboxed, VAC/anti-cheat games are not supported. Back up your data first.

Website: [apoben.github.io/LodOS](https://apoben.github.io/LodOS/) · Docs: [Getting Started](docs/GETTING_STARTED.md) · [Devices](docs/DEVICES.md) · [FAQ](docs/FAQ.md) · [Troubleshooting](docs/TROUBLESHOOTING.md) · [Changelog](CHANGELOG.md) · [Architecture](docs/ARCHITECTURE.md) · [Build guide](docs/BUILDING.md) |

---

## What is LodOS?

LodOS aims to provide a Debian desktop on Android without root or companion apps such as Termux, Termux:X11, or VNC. Its Wayland host, `lodos-wl`, displays a Linux desktop in the Android app.

Most Android PC-gaming projects focus on Adreno. LodOS also targets Mali with open drivers, while keeping the system rootless and aiming for a single APK.

| Component | Current status |
|---|---|
| Debian 13 | Runs rootless. The fast `tawcroot` backend is the default. The file manager opens in about 1.2 s on the POCO X7 Pro. |
| `lodos-wl` | Wayland host on Android with zero-copy GPU presentation (AHardwareBuffer), about 110 FPS in our compositor benchmark. Scrolling inside GTK apps is slower: 46-52 FPS. |
| Phosh | Phone desktop on the POCO X7 Pro; the compositor restarts itself if it crashes. |
| Mali GPU | Mesa PanVK on kbase (`/dev/mali0`, Mali-G720) with Zink for OpenGL. LodOS gives the desktop GPU priority over apps, so Android's own UI stays responsive under heavy load. |
| Windows games | Wine + FEX + DXVK (GameNative/Winlator components) run on the phone, launched from the LodOS Game Center with a virtual gamepad. |
| Steam | Sign in with your own account, download owned games, play from the Game Center with in-game Steam overlay. Many games do not run yet, see [compat.md](docs/compat.md). |
| Website | Done: new landing page with Vanilla OS-style sections, generic requirements, Steam overview, TR/EN bilingual content. |
| Linux apps | Debian arm64 packages install with `sudo apt` (no password; Android's app sandbox is the real boundary). |
| Adreno GPU | Turnip is the target for Adreno tablets. |
| `lodos-fg` | Early FSR 1 upscaling and frame-generation work. |

## Known gaps

- Some in-game videos in Windows games may not play: the video codecs they need are not included for licence reasons.

## Architecture

See the [architecture guide](docs/ARCHITECTURE.md) for details. At a glance, the Android app hosts the display and session, Debian runs under `tawcroot` (or `proot` for package installs), and the guest loads the appropriate GPU driver directly.

| Path | Purpose |
|---|---|
| `android/` | Android app, setup, session lifecycle, and display |
| `native/lodos-wl/` | Wayland host |
| `native/lodos-init/` | Lightweight guest init |
| `native/lodos-rootfs/`, `lodos-audio/`, `elogind-shim/` | Root filesystem, audio, and session helpers |
| `scripts/` | Build and device workflows |
| `docs/research/` | Measurements and technical notes |
| `patches/` | Documented changes to upstream projects |

## Build

The [build guide](docs/BUILDING.md) has the complete setup. Development requires Linux, Android SDK/NDK, JDK 17, Rust stable, and `cargo-ndk`. For a local build:

```sh
source orch/env.sh
scripts/build-proot.sh
scripts/build-rs.sh native/lodos-wl --features headless
scripts/stage-jnilibs.sh
cd android && ./gradlew :app:assembleDebug
```

LodOS is one sideloadable app (`org.lodos.app`) with **targetSdk 28**, on purpose. Since Android 10, apps with a newer target may not run programs from their own data folder, and that is where the whole Linux system, `apt` and Wine live. The cost: it cannot be on the Play Store, and Android may say that the app was built for an older version. [Details](docs/FAQ.md#why-does-lodos-target-an-old-android-version-targetsdk-28).

## Try on a PC

```sh
scripts/pc-guest.sh setup
scripts/pc-desktop.sh phosh
```

## Upstream contributions

LodOS documents reusable fixes for upstream projects. See the [tawcroot notes](patches/tawc/README.md) and [PanVK-kbase notes](patches/panvk-kbase/README.md). The project’s upstreaming status is tracked in [UPSTREAM.md](UPSTREAM.md).

## Contributing and license

See [CONTRIBUTING.md](CONTRIBUTING.md) to get involved. LodOS is licensed under [GPL-3.0-or-later](LICENSE); third-party components and their licenses are listed in [THIRD_PARTY.md](THIRD_PARTY.md).
