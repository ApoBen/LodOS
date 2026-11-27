Linux Terminal is a separate launcher entry backed by Termux terminal-view/terminal-emulator PTY.
It runs `/bin/bash -l` inside the app's Debian rootfs through the same proot launch builder and lite-mode settings as LodOS.
The terminal session is retained across activity recreation; it does not launch the desktop display.

## Phone audio validation (T087)

`scripts/phone-audio-test.sh` builds and installs the debug APK, starts `DisplayActivity`, then invokes `GuestSessionService` through a debug-only extra on the exported launcher activity. The managed guest plays a 3 second 440 Hz tone through PulseAudio's FIFO, the packaged static relay, and the app-owned `lodos-audio` AAudio process. The script captures `dumpsys audio` and `dumpsys media.audio_flinger` in `/tmp/T087.dumpsys`, reports the app UID's active track, then stops the service and checks for leftover audio/proot processes. The debug extra grants shell access to the runtime socket only for this validation path.
