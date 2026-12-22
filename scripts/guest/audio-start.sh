#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Guest-side launcher; the app binds its host socket at /run/lodos/audio.sock.
# Usage: sh /usr/share/lodos/audio-start.sh (inside the guest; drops root to uid 65534)
set -eu
if [ "$(id -u)" -eq 0 ]; then
  exec setpriv --reuid=65534 --regid=65534 --clear-groups /bin/bash "$0" "$@"
fi
mkdir -p /run/lodos/pulse
rm -f /run/lodos/pulse/native.sock /run/lodos/pulse/sink.fifo
# The relay waits for the sink in a helper, so PulseAudio itself replaces this shell (Android limits child processes).
(
  for i in $(seq 1 100); do
    [ -S /run/lodos/pulse/native.sock ] && [ -p /run/lodos/pulse/sink.fifo ] && break
    sleep 0.1
  done
  [ -p /run/lodos/pulse/sink.fifo ] || exit 1
  if [ -n "${LODOS_AUDIO_RELAY:-}" ] && [ -x "$LODOS_AUDIO_RELAY" ]; then
    RELAY=$LODOS_AUDIO_RELAY
  else
    RELAY=/usr/lib/lodos/lodos-audio-relay
  fi
  if [ -x "$RELAY" ]; then exec "$RELAY" --fifo /run/lodos/pulse/sink.fifo --sock /run/lodos/audio.sock; fi
  exec socat -u OPEN:/run/lodos/pulse/sink.fifo,rdonly UNIX-CONNECT:/run/lodos/audio.sock
) &
exec pulseaudio -n --daemonize=no --exit-idle-time=-1 --use-pid-file=no --realtime=no \
  --high-priority=no --disable-shm=yes --log-target=stderr --log-level=warn \
  -F "${LODOS_PULSE_CONFIG:-/usr/share/lodos/pulse-lodos.pa}"
