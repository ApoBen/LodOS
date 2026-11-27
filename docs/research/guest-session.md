Linux Terminal is a separate launcher entry backed by Termux terminal-view/terminal-emulator PTY.
It runs `/bin/bash -l` inside the app's Debian rootfs through the same proot launch builder and lite-mode settings as LodOS.
The terminal session is retained across activity recreation; it does not launch the desktop display.

## Phone audio validation (T087)

`scripts/phone-audio-test.sh` builds and installs the debug APK, then invokes `GuestSessionService` through a debug-only extra on the exported launcher activity. The service starts `AudioBridge` and launches a short app-UID proot guest with `GuestLaunch`; that guest runs `audio-start.sh` and plays a 3 second 440 Hz tone through PulseAudio's FIFO, the packaged static relay, and AAudio. PulseAudio runs as the guest's unprivileged nobody uid because proot presents the app process as guest root. The AAudio backend treats positive `AAudioStream_write` results as written frame counts; ndk 0.9 wraps those results as `__Unknown(n)` errors. The phone run captured an active AAudio track for app UID 10295 and 592,380 PCM bytes. The script captures `dumpsys audio` and `dumpsys media.audio_flinger` in `/tmp/T087.dumpsys`, then stops the app and checks for leftover audio/proot processes.
