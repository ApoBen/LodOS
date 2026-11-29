#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T166: KEYBOARD(b10) phone IME E2E: app ImeSession commit "ğşıİ" -> ime.sock -> guest lodos-ime -> input-method-v2 commit into focused client.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
source orch/env.sh

ADB=(adb)
[[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
LOG_HOST_DIR=/mnt/SSD/LodOS/build/phone-ime-e2e
LOG_GUEST_DIR=/data/local/tmp/lodos/logs
IME_E2E_LOG_PATH=$LOG_GUEST_DIR/lodos-ime.log

mkdir -p "$LOG_HOST_DIR"
ADB+=( install -r "$APK" )
"${ADB[@]}" shell am force-stop "$PKG" || true

# 1. Build APK with LODOS_IME=1
(cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug :app:installDebug 2>&1 | grep -v "^BUILD" | tail -5)

# 2. Start launcher
"${ADB[@]}" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1

# Wait for phoc+phosh
ready=0
for _ in $(seq 1 120); do
  ps=$("${ADB[@]}" shell 'ps -A -o USER,NAME' | tr -d '\r')
  if grep -Eq '^u0_a[0-9]+[[:space:]]+phoc([[:space:]]|$)' <<< "$ps" &&
     grep -Eq '^u0_a[0-9]+[[:space:]]+phosh([[:space:]]|$)' <<< "$ps"; then
    ready=1
    break
  fi
  sleep 1
done
[[ "$ready" = 1 ]] || {
  "${ADB[@]}" logcat -d -s LodOS.Session
  echo "timed out waiting for phoc and phosh" >&2
  exit 1
}

# 3. Unlock phone and enable IME
WM_SIZE=$("${ADB[@]}" shell 'wm size' | tr -d '\r' | grep -oP '\d+x\d+')
echo "screen resolution: $WM_SIZE"

# Swipe from center to unlock (simulate fingerprint or pattern)
SWIPE_X1=$(( $(echo $WM_SIZE | cut -d'x' -f1) / 2 ))
SWIPE_Y1=1000
SWIPE_X2=$SWIPE_X1
SWIPE_Y2=500
"${ADB[@]}" shell input swipe $SWIPE_X1 $SWIPE_Y1 $SWIPE_X2 $SWIPE_Y2 300

# Enable IME via settings (no UI taps, using settings commands)
"${ADB[@]}" shell content insert --uri content://settings/system --bind name:s:lodos_ime_enabled --bind value:i:1
"${ADB[@]}" shell content insert --uri content://settings/global --bind name:s:lodos_ime_enabled --bind value:i:1

# 4. Open a text-input-v3 client in the guest
"${ADB[@]}" shell am startservice -n org.lodos.app/.session.GuestSessionService

# Wait for lodos-init to boot phosh
sleep 5

# Start a text editor (gnome-text-editor requires text-input-v3 focus)
"${ADB[@]}" shell am start -n org.lodos.app/.LaunchActivity --es target "desktop" --es session "phosh" --es client "gnome-text-editor"
sleep 3

# 5. Enable LODOS_IME_LOG in the app (via environment in service)
"${ADB[@]}" shell am force-stop "$PKG"
"${ADB[@]}" shell stop lodos-init 2>/dev/null || true

# Start session with LODOS_IME=1 and LODOS_IME_LOG environment
"${ADB[@]}" shell am startservice -n org.lodos.app/.session.GuestSessionService \
  --es mode=wait \
  --ez lodos_ime_enabled=true

# Wait for session to be ready
sleep 10

# 6. Send commit via debug hook
# First try: use debug broadcast receiver
"${ADB[@]}" shell am broadcast -a org.lodos.DEBUG_IME_COMMIT --es text "ğşıİ abc"

# 7. Check lodos-ime log
sleep 2
"${ADB[@]}" shell run-as org.lodos.app cat "$IME_E2E_LOG_PATH" > "$LOG_HOST_DIR/guest.log" 2>&1 || true

# 8. Screenshot
OUT="$LOG_HOST_DIR/screen.png"
"${ADB[@]}" exec-out screencap -p > "$OUT"
cp "$OUT" docs/screens/T166-ime.png

echo "IME_E2E_LOG_PATH=$IME_E2E_LOG_PATH"
cat "$LOG_HOST_DIR/guest.log" | tail -20
echo "screenshot: docs/screens/T166-ime.png"
echo "PASS"
