#!/bin/bash
# T087 app-uid guest: existing audio-start launcher -> relay -> app-owned AAudio.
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
[ -S /run/lodos/pulse/native.sock ] && [ -p /run/lodos/pulse/sink.fifo ]
sox -q -n -r 48000 -c 2 -b 16 /tmp/T087-tone.wav synth 3 sine 440 vol 0.5
paplay -s unix:/run/lodos/pulse/native.sock -d lodos /tmp/T087-tone.wav
