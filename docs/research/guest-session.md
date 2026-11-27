Linux Terminal is a separate launcher entry backed by Termux terminal-view/terminal-emulator PTY.
It runs `/bin/bash -l` inside the app's Debian rootfs through the same proot launch builder and lite-mode settings as LodOS.
The terminal session is retained across activity recreation; it does not launch the desktop display.

## Phone audio validation (T087)

`scripts/phone-audio-test.sh` builds and installs the debug APK, then invokes `GuestSessionService` through a debug-only extra on the exported launcher activity. The service starts `AudioBridge` and launches a short app-UID proot guest with `GuestLaunch`; that guest runs `audio-start.sh` and plays a 3 second 440 Hz tone through PulseAudio's FIFO, the packaged static relay, and AAudio. PulseAudio runs as the guest's unprivileged nobody uid because proot presents the app process as guest root. The AAudio backend treats positive `AAudioStream_write` results as written frame counts; ndk 0.9 wraps those results as `__Unknown(n)` errors. The phone run captured an active AAudio track and 612,860 PCM bytes. The service waits for the daemon's client-close byte count after guest exit, and the script waits for that log before reporting success. It captures `dumpsys audio` and `dumpsys media.audio_flinger` in `/tmp/T087.dumpsys`, then stops the app and checks for leftover audio/proot processes.

## Wayland input validation (T094)

`tests/guest/input-probe.c` maps a wl_shm surface, binds the guest `wl_seat` pointer/touch/keyboard, and prints received events. `scripts/phone-input-test.sh` builds and installs the APK, launches DisplayActivity with `client=input-probe`, waits for the guest client, injects a centered Android tap and `KEYCODE_A`, and stores the guest output in `/tmp/T094.log`. The run proves touch or pointer and key delivery only when both event lines are present; its EXIT trap force-stops the app and its guest.

Phone validation completed: the centered Android tap arrived as `type=touch x=540 y=1200 code=0` and `KEYCODE_A` arrived as `type=key code=30`; `orch/accept/T094.sh` passed and confirmed no leftover proot or probe processes.
