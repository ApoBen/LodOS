# Getting Started with LodOS

> [Türkçe (GETTING_STARTED.tr.md)](GETTING_STARTED.tr.md) | [FAQ](FAQ.md) | [Troubleshooting](TROUBLESHOOTING.md) | [Supported Devices](DEVICES.md)

LodOS brings a full Debian 13 Linux desktop to Android without root. No Termux, no VNC, no companion apps: one APK runs everything — a Linux session, its display, and the touch controls. It is free and open-source software ([GPL-3.0-or-later](../LICENSE)).

> **Development status:** no installable APK has been published yet. This guide describes the app as it is being built; details may change. If you want to build it yourself, see the [build guide](BUILDING.md).

## Requirements

- Android 10 or newer, 64-bit ARM (`arm64-v8a`) device.
- GPU: Mali (PanVK drivers) or Adreno (Turnip). See [Supported Devices](DEVICES.md) for what is verified.
- 4–6 GB RAM works in automatic Lite mode; 8 GB recommended; 12 GB+ for heavier use.
- 2–4 GB of free storage for Linux, more for games.

## First launch

1. Install and open the LodOS app. The setup wizard has three steps: Welcome, Linux Rootfs, Ready.
2. In the Rootfs step, press **Install Rootfs**. LodOS downloads, verifies, and extracts the Debian 13 system into the app's private storage. The installer shows named stages: download, extract, setup, desktop packages, first boot.
3. When it finishes, press **Start LodOS**. The desktop takes a few seconds to appear.

On first launch, LodOS also offers a short background-reliability check. Android (and battery savers on Xiaomi/POCO/Redmi phones) can kill background Linux processes. The screens walk you through disabling child-process restrictions in Developer Options, exempting LodOS from battery optimization, and enabling autostart on Xiaomi-family ROMs. Skipping them may cause the session to be stopped by Android.

## Desktop basics

The desktop is Phosh, a touch-friendly Linux shell. Swipe gestures work natively:

- **Open apps:** open the app grid from the bottom bar and tap an app. Linux apps install with `sudo apt` (no password needed).
- **Switch apps / overview:** swipe up from just inside the bottom edge. This opens the overview, where you can switch apps or close them by swiping a window away. Android's back button/gesture does the same (it never exits the LodOS app); when the on-screen keyboard is visible, back hides the keyboard first.
- **Top panel:** swipe down from just inside the top edge.
- **Long-press:** in apps like Files, a long-press opens the context menu (right click).
- **Keyboard:** the on-screen keyboard (squeekboard) pops up in text fields; it includes English and Turkish layouts. A physical USB or Bluetooth keyboard works too.
- **Files:** your Android shared storage can be made available inside Linux, but only if you grant storage access; otherwise Linux stays fully isolated.

## Game Center

The Game Center is LodOS's own game library, in the Linux app grid. Windows games run through Wine with CPU translation, launched per game with your own settings.

- **Add games:** add your game files/executables from the Game Center. Installed Steam games appear automatically once you sign in.
- **Steam:** sign in with your own Steam account (you type your credentials yourself; they are never stored in plain text or logged). Browse your owned games, install them with progress, and launch from the Game Center.
- **On-screen gamepad:** a virtual gamepad overlays the game for touch play; paired Bluetooth/USB controllers also work. Touch controls are per game.
- **Per-game settings:** resolution, FPS cap, DXVK/Proton versions, and more, editable per game.
- **Performance overlay:** an FPS/performance HUD (frame rate, frametime, CPU/GPU load, temperatures) can be shown over the display.

## Reporting bugs

- Use the in-app **Bug report** button. The exported report is redacted automatically: e-mail addresses, personal paths, device serials, and local IP addresses are stripped.
- Or open an issue on the repository following the templates in [CONTRIBUTING.md](../CONTRIBUTING.md). Include your device model, GPU, Android version, and redacted logs. Never post personal serial numbers or unredacted file paths.