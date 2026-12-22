#!/usr/bin/env bash
# T110: exercise the normal launcher -> desktop session path on the phone.
# Usage: ANDROID_SERIAL=<phone> bash scripts/phone-launcher-desktop-test.sh
# Needs: phone, adb, ADB_SERIAL environment, org.lodos.app installed with phosh

# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
set -euo pipefail
cd "$(dirname "$0")/.."
source orch/env.sh

ADB=(adb)
[[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
OUT=build/phone-launcher-desktop
mkdir -p "$OUT" docs/screens

(cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug)
"${ADB[@]}" install -r "$APK"
"${ADB[@]}" shell am force-stop "$PKG" || true
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1

ready=0
for _ in $(seq 1 120); do
  ps=$("${ADB[@]}" shell 'ps -A -o USER,NAME' | tr -d '\r')
  if grep -Eq '^u0_a[0-9]+[[:space:]]+phoc([[:space:]]|$)' <<< "$ps" &&
     grep -Eq '^u0_a[0-9]+[[:space:]]+phosh([[:space:]]|$)' <<< "$ps"; then
    ready=1
    break
  fi
  if "${ADB[@]}" logcat -d -s LodOS.Session | grep -q 'state=Failed'; then
    "${ADB[@]}" logcat -d -s LodOS.Session
    exit 1
  fi
  sleep 1
done
[[ "$ready" = 1 ]] || {
  "${ADB[@]}" logcat -d -s LodOS.Session
  echo "timed out waiting for phoc and phosh" >&2
  exit 1
}

sleep 2
scripts/lodos-screencap.sh "$OUT/T110.png"
cp "$OUT/T110.png" docs/screens/T110-launcher-phosh.png
echo "PHONE_LAUNCHER_DESKTOP READY"
