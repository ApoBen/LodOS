# Getting Started with LodOS

> [Türkçe (GETTING_STARTED.tr.md)](GETTING_STARTED.tr.md) | [FAQ](FAQ.md) | [Troubleshooting](TROUBLESHOOTING.md) | [Supported Devices](DEVICES.md)

LodOS runs a Debian 13 Linux desktop on Android without root, Termux or VNC. It is free software ([GPL-3.0-or-later](../LICENSE)).

> No APK is published yet. To build one, see the [build guide](BUILDING.md).

## Requirements

- Android 10 or newer, 64-bit ARM.
- Mali (tested: G720) or Adreno (tested: 740). See [Supported Devices](DEVICES.md).
- Free storage: about 1 GB for Terminal, 2.5 GB for Lite and Normal, 5 GB for Mega, more for games.

## First start

1. Install and open LodOS.
2. Choose the look (dark, light, or the same as the device).
3. Choose an edition: Terminal, Lite, Normal or Mega. The screen shows what each one downloads and needs. You can grow to a bigger edition later.
4. Wait while the system is downloaded, unpacked and set up. Use Wi-Fi and keep the app open.

Android 12 and later can stop apps with many background processes. Follow the screen that LodOS shows: turn off the child process restriction in Developer options, exclude LodOS from battery optimisation, and on Xiaomi phones allow autostart.

## The desktop

- **Apps:** open the app grid and tap. Add more with `sudo apt install` in the console (no password), or with **Software** (Normal and Mega).
- **Overview:** swipe up from just inside the bottom edge, or use Android's back gesture. Back hides the keyboard first.
- **Top panel:** swipe down from just inside the top edge.
- **Right click:** long press.
- **LodOS settings:** "LodOS Settings" in the app list.
- **Files:** LodOS cannot see your phone's files. Send a file with *Share → LodOS*, or open *LodOS* in Android's Files app.

## Steam and Windows games

Open the Game Center, sign in with your own Steam account, install a game and start it. The first Windows game also needs a separate package, which the app offers to download. Not every game runs; see [OYUNLAR.md](OYUNLAR.md).

## Before you rely on it

Linux programs, including store apps, are not isolated from each other: each can read everything inside LodOS. Install only software you trust.

## Reporting bugs

Use **Bug report** in the app, or open an issue as described in [CONTRIBUTING.md](../CONTRIBUTING.md). Check the report before you post it.
