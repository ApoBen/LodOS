Linux Terminal is a separate launcher entry backed by Termux terminal-view/terminal-emulator PTY.
It runs `/bin/bash -l` inside the app's Debian rootfs through the same proot launch builder and lite-mode settings as LodOS.
The terminal session is retained across activity recreation; it does not launch the desktop display.
