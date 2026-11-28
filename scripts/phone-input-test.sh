#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T094: send Android touch/key input through the guest Wayland seat and capture client events.
set -euo pipefail
cd "$(dirname "$0")/.."
source orch/env.sh
SERIAL=${SERIAL:-${ANDROID_SERIAL:-$(adb get-serialno 2>/dev/null)}}
A=(adb -s "$SERIAL")
PKG=org.lodos.app
cleanup() { set +e; "${A[@]}" shell am force-stop "$PKG" >/dev/null 2>&1; }
trap cleanup EXIT INT TERM

android/gradlew -p android -Pkotlin.compiler.execution.strategy=in-process :app:assembleDebug
"${A[@]}" install -r android/app/build/outputs/apk/debug/app-debug.apk
"${A[@]}" shell am force-stop "$PKG"
"${A[@]}" logcat -c
"${A[@]}" shell am start -W -n "$PKG/.DisplayActivity" --es client input-probe

ready=0
for _ in $(seq 1 360); do
  if "${A[@]}" shell run-as "$PKG" cat /data/user/0/org.lodos.app/cache/input-probe.log 2>/dev/null | grep -q LODOS_INPUT_READY; then ready=1; break; fi
  sleep 1
done
if [ "$ready" -ne 1 ]; then
  "${A[@]}" logcat -d -s LODOS_DISPLAY | tee /tmp/T094.log || true
  echo 'input probe did not become ready' >&2
  exit 1
fi
size=$("${A[@]}" shell wm size | sed -nE 's/.*Physical size: ([0-9]+)x([0-9]+).*/\1 \2/p' | head -1 | tr -d '\r')
read -r width height <<<"$size"
: "${width:?could not read display width}" "${height:?could not read display height}"
"${A[@]}" shell input tap "$((width / 2))" "$((height / 2))"
sleep 1
"${A[@]}" shell input keyevent 29
sleep 1
for _ in $(seq 1 20); do
  if "${A[@]}" logcat -d -s LODOS_DISPLAY | grep -q 'guest client exited'; then break; fi
  sleep 1
done
"${A[@]}" logcat -d -s LODOS_DISPLAY | tee /tmp/T094.log
if ! grep -qE 'LODOS_INPUT_RX type=(touch|pointer)' /tmp/T094.log; then echo 'no touch/pointer event received' >&2; exit 1; fi
if ! grep -qE 'LODOS_INPUT_RX type=key' /tmp/T094.log; then echo 'no key event received' >&2; exit 1; fi
echo 'PHONE_INPUT PASS'
