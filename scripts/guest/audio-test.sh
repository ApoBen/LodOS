#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T087 app-uid guest: existing audio-start launcher -> relay -> app-owned AAudio.
# Usage: /bin/bash /tmp/T087-audio-test.sh (APK asset started by GuestSessionService)
# Needs: phone
set -euo pipefail
"/tmp/T087-audio-start.sh" >/tmp/T087-pulse.log 2>&1 &
START_PID=$!
cleanup() {
  kill "$START_PID" 2>/dev/null || true
  wait "$START_PID" 2>/dev/null || true
}
trap cleanup EXIT INT TERM
for _ in $(seq 100); do
  [ -S /run/lodos/pulse/native.sock ] && [ -p /run/lodos/pulse/sink.fifo ] && break
  sleep .1
done
if [ ! -S /run/lodos/pulse/native.sock ] || [ ! -p /run/lodos/pulse/sink.fifo ]; then
  cat /tmp/T087-pulse.log >&2
  echo 'PulseAudio socket/FIFO did not become ready' >&2
  exit 1
fi
sox -q -n -r 48000 -c 2 -b 16 /tmp/T087-tone.wav synth 3 sine 440 vol 0.5
paplay -s unix:/run/lodos/pulse/native.sock -d lodos /tmp/T087-tone.wav || {
  cat /tmp/T087-pulse.log >&2
  exit 1
}
