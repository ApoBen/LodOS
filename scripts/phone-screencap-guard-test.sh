#!/bin/bash
# Test lodos-screencap guard: post a heads-up notification, verify it refuses; clear notification, verify capture.
set -euo pipefail; export LC_ALL=C
cd "$(dirname "${BASH_SOURCE[0]}")/.."; source orch/env.sh

OUT=/tmp/lodos-screencap-test.png
cleanup() {
  rm -f "$OUT" "$OUT.tmp"
  source orch/env.sh && adb shell "am force-stop com.android.shell" 2>/dev/null || true
}
trap cleanup EXIT

clear_notification() {
  source orch/env.sh && adb shell "pm clear com.android.shell" 2>/dev/null || true
  sleep 0.5
  source orch/env.sh && adb shell "am force-stop com.android.shell" 2>/dev/null || true
  sleep 0.5
  source orch/env.sh && adb shell "am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -n com.android.shell/com.android.shell" 2>/dev/null || true
  sleep 0.5
  "${A[@]}" shell "am start -n org.lodos.app/org.lodos.app.LauncherActivity" 2>/dev/null || true
  sleep 1
}

A=(adb -s "${ANDROID_SERIAL:-emulator-5554}")

# Test 1: with heads-up notification, should refuse
echo "Test 1: post heads-up, expect REFUSED..."
"${A[@]}" shell "cmd notification post -S bigtext -t lodos-test lodos-test test lodos-test" 2>&1
sleep 1

echo "Running screencap..."
if ./scripts/lodos-screencap.sh "$OUT" 2>&1; then
  echo "ERROR: Expected REFUSED but got success" >&2; exit 1
else
  echo "HEADSUP_REFUSED=1"
fi

# Test 2: clear notification and capture
echo "Test 2: clear notification, expect capture..."
# Swipe down to dismiss the notification shade
"${A[@]}" shell input swipe 500 2000 500 500 300 >/dev/null 2>&1
sleep 0.5
# Swipe up to dismiss notification shade completely
"${A[@]}" shell input swipe 500 500 500 2000 300 >/dev/null 2>&1
sleep 0.5
# Force stop and restart systemui to clear the shade
"${A[@]}" shell am force-stop com.android.systemui >/dev/null 2>&1
sleep 0.5
"${A[@]}" shell monkey -p com.android.systemui -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 1
# Launch LodOS in front
"${A[@]}" shell am start -n org.lodos.app/org.lodos.app.LauncherActivity >/dev/null 2>&1
sleep 2

if source orch/env.sh && ./scripts/lodos-screencap.sh "$OUT" >/dev/null; then
  if [[ -f "$OUT" ]] && [[ $(stat -c%s "$OUT") -gt 0 ]]; then
    echo "CLEAN_CAPTURED=1"
  else
    echo "ERROR: Capture file empty or missing" >&2; exit 1
  fi
else
  echo "ERROR: Expected capture but got failure" >&2; exit 1
fi
