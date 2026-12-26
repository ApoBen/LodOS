[English](README.md) | [Türkçe](README.tr.md)

<p align="center"><img src="branding/lodos-mark.svg" width="96" alt=""></p>

<h1 align="center">LodOS</h1>

<p align="center"><b>A Linux computer in your pocket.</b><br>One Android app, no root: a real Debian desktop, and your PC games.</p>

<p align="center">
  <img alt="Status: pre-alpha" src="https://img.shields.io/badge/status-pre--alpha-orange?style=flat-square">
  <img alt="License: GPL-3.0-or-later" src="https://img.shields.io/badge/license-GPL--3.0--or--later-blue?style=flat-square">
  <img alt="Android 10 or newer, arm64" src="https://img.shields.io/badge/Android-10%2B%20arm64-3DDC84?style=flat-square">
</p>

<p align="center"><a href="https://apoben.github.io/LodOS/"><img src="docs/media/oyunlar-en.gif" width="640" alt="Assetto Corsa, Alien: Isolation, Portal 2 and Blasphemous running in LodOS on a Galaxy Tab S9 Ultra"></a></p>

<p align="center"><a href="https://apoben.github.io/LodOS/"><b>Watch the films on the website</b></a></p>

> [!IMPORTANT]
> **There is no download yet.** The first APK, 0.1.0-pre-alpha, is on its way: star or watch the repository to hear about it, or [build it from source](docs/BUILDING.md).
>
> It is a pre-alpha: expect crashes and back up your data first. Flatpak apps are **not sandboxed** in LodOS, and games with VAC or other anti-cheat are not supported.

## What you get

**Your PC games.** Kaset puts them on one shelf. Sign in to Steam, download the games you own, and play with touch controls, a controller, or a keyboard and mouse. Many games do not run yet.

**A real Linux desktop.** Debian 13 with a touch-friendly desktop, sound, a terminal, `apt` and an app store. The programs are the same ones you use on a computer, not mobile versions.

**One app.** No root, no Termux, no VNC. Linux, display and sound all come inside LodOS.

<p align="center"><img src="docs/media/masaustu.gif" width="640" alt="A penguin drawn in Krita flies to a jet engine in FreeCAD and a circuit board in KiCad"></p>

## Will it run on my device?

You need Android 10 or newer and a 64-bit ARM processor; 8 GB of RAM and 8 GB of free storage are recommended, plus room for your games. Games were tested on two devices. Don't expect games on Samsung Xclipse or PowerVR graphics for now.

| Game | Galaxy Tab S9 Ultra<br>Adreno 740 | POCO X7 Pro<br>Mali-G720 |
|---|---|---|
| Stardew Valley | Complete | Complete, red and blue swapped |
| Oxygen Not Included | Complete | Gets in game, about 13 fps |
| Blasphemous | Plays | Gets in game |
| Alien: Isolation | Plays | Starts |
| Portal 2 | Plays | not tried |
| Portal | Plays, launch option typed by hand | not tried |
| 60 Seconds! Reatomized | Plays | not tried |
| Assetto Corsa | Gets in game, set up by hand | not tried |
| Control | not tried | Starts |
| Metro Exodus, Forza Horizon 4 | Do not start | not tried |

<sub>**Complete:** saves, and continues after a restart. **Plays:** at least 10 minutes at 30 fps or more on average, no crash. **Gets in game:** a new game opens and you can walk. **Starts:** title screen only.</sub>

Measurements: [tested games](docs/OYUNLAR.md) (Turkish) · Your device: [device list and how to report](docs/DEVICES.md)

**Known gaps:** some in-game videos do not play, because their codecs are left out for licence reasons. Blender and Audacity do not run yet.

## How it works

The Android app is written in Kotlin; the Wayland host and system helpers are in Rust. Debian runs under `tawcroot`, a rootless loader. The desktop and games are drawn on the device's own GPU: Turnip on Adreno, PanVK or Arm's driver on Mali. PC games run through Wine, FEX and DXVK. More in the [architecture guide](docs/ARCHITECTURE.md).

| Folder | What is in it |
|---|---|
| `android/` | The app: setup, session, display, Kaset |
| `native/` | Wayland host (`lodos-wl`), init, audio and other helpers |
| `scripts/` | Build, PC desktop and device tests |
| `patches/` | Our fixes to other projects ([status](UPSTREAM.md)) |

You can try the desktop on a Linux PC, without an Android device:

```sh
scripts/pc-guest.sh setup
scripts/pc-desktop.sh phosh
```

## Contributing

A report from a device we don't have is worth as much as code. Start with [CONTRIBUTING.md](CONTRIBUTING.md) and the [build guide](docs/BUILDING.md).

LodOS is made by one person, with the help of AI tools. No step counts as done until it is tested on a real device.

## License

[GPL-3.0-or-later](LICENSE). LodOS stands on Debian, Phosh, Mesa, Wine, FEX, DXVK, GameNative, Winlator and others; all are listed in [THIRD_PARTY.md](THIRD_PARTY.md).

[Getting started](docs/GETTING_STARTED.md) · [FAQ](docs/FAQ.md) · [Troubleshooting](docs/TROUBLESHOOTING.md) · [Changelog](CHANGELOG.md) · [Draft release notes](docs/release-notes/0.1.0-pre-alpha.md)
