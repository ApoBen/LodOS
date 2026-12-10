#!/usr/bin/env bash
# Phone mic capture check (T506): installed app's AAudio input daemon must deliver non-silent PCM
# while LodOS is in front. Prints MIC_SIGNAL=1 on success, exits 1 otherwise.
# Usage: scripts/phone-mic-test.sh
# Needs: phone
# shortcut: RECORD_AUDIO is granted with `pm grant` (our package only, reversible via pm revoke) because
#   the system prompt cannot be tapped without input injection; the in-app prompt path is not exercised here.
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
set -euo pipefail
cd "$(dirname "$0")/.."
source orch/env.sh
SERIAL=${SERIAL:-${ANDROID_SERIAL:-$(adb get-serialno 2>/dev/null)}}
A=(adb -s "$SERIAL")
PKG=org.lodos.app
LOG=files/logs/mic.log
cleanup() {
  set +e
  "${A[@]}" shell am force-stop "$PKG" >/dev/null 2>&1
}
trap cleanup EXIT INT TERM

android/gradlew -p android -Pkotlin.compiler.execution.strategy=in-process :app:assembleDebug
"${A[@]}" install -r android/app/build/outputs/apk/debug/app-debug.apk
"${A[@]}" shell pm grant "$PKG" android.permission.RECORD_AUDIO

"${A[@]}" shell am force-stop "$PKG"
"${A[@]}" shell run-as "$PKG" rm -f "$LOG"
"${A[@]}" shell am start -n "$PKG/.MainActivity" >/dev/null

SIGNAL=0
for _ in $(seq 1 60); do
  L=$("${A[@]}" shell run-as "$PKG" cat "$LOG" 2>/dev/null | tr -d '\r' | grep '^\[lodos-mic\] bytes=' | tail -1 || true)
  if [[ "$L" =~ bytes=([0-9]+)\ peak=([0-9]+) ]] && (( BASH_REMATCH[1] > 0 && BASH_REMATCH[2] > 0 )); then
    SIGNAL=1; break
  fi
  sleep 0.5
done
echo "last: ${L:-none}"
if [ "$SIGNAL" -ne 1 ]; then
  "${A[@]}" shell run-as "$PKG" tail -5 "$LOG" 2>/dev/null | tr -d '\r' >&2 || true
  echo "MIC_SIGNAL=0" >&2
  exit 1
fi

# Mute check: once the app is stopped the capture daemon must be gone.
"${A[@]}" shell am force-stop "$PKG"
sleep 1
if "${A[@]}" shell ps -A | tr -d '\r' | grep -q '[l]iblodos_audio'; then
  echo "mic daemon still running after force-stop" >&2
  exit 1
fi
echo "MIC_SIGNAL=1"
