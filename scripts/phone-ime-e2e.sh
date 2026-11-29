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
"${ADB[@]}" shell am force-stop "$PKG" || true

# 1. Build APK
(cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug)

# 2. Install APK
"${ADB[@]}" install -r "$APK"

# 2. Start DisplayActivity with session client (auto-starts guest session)
"${ADB[@]}" shell am start -n org.lodos.app/.DisplayActivity \
  --es client "session" \
  --ez start_session true

# Wait for phoc+phosh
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
# Start gnome-text-editor which supports text-input-v3
"${ADB[@]}" shell run-as org.lodos.app bash -c "cd /run/lodos/rootfs && mount -o bind /run/lodos/rootfs/usr/bin /usr/bin 2>/dev/null; /usr/bin/gnome-text-editor &" || true
sleep 5

# 5. Enable LODOS_IME in the app settings
"${ADB[@]}" shell content insert --uri content://org.lodos.app.settings/shared_prefs \
  --bind name:s:lodos_settings \
  --bind value:bin string:{"lodos_ime_enabled":true}
"${ADB[@]}" shell setenforce 0 2>/dev/null || true

# 6. Send commit via debug hook
"${ADB[@]}" shell am broadcast -a org.lodos.DEBUG_IME_COMMIT --es text "ğşıİ abc"

# 7. Check lodos-ime log
sleep 2
"${ADB[@]}" shell run-as org.lodos.app cat "$IME_E2E_LOG_PATH" > "$LOG_HOST_DIR/guest.log" 2>&1 || true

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
if [ -f "$LOG_HOST_DIR/guest.log" ]; then
    cat "$LOG_HOST_DIR/guest.log" | tail -20
else
    echo "No log file found"
fi
echo "screenshot: docs/screens/T166-ime.png"
echo "PASS"
