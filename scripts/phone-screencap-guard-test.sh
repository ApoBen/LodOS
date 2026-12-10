#!/bin/bash
# Test lodos-screencap guard: post a heads-up notification, verify it refuses; clear notification, verify capture.
set -euo pipefail; export LC_ALL=C
cd "$(dirname "${BASH_SOURCE[0]}")/.."; source orch/env.sh

OUT=/tmp/lodos-screencap-test.png
cleanup() {
  rm -f "$OUT" "$OUT.tmp"
  source orch/env.sh && adb shell "cmd notification cancel -t LodOS lodos-test" 2>/dev/null || true
}
trap cleanup EXIT

A=(adb -s "${ANDROID_SERIAL:-emulator-5554}")

# Test 1: with heads-up notification, should refuse
echo "Test 1: post heads-up, expect REFUSED..."
"${A[@]}" shell "cmd notification post -S bigtext -t LodOS lodos-test test lodos-test" 2>/dev/null
sleep 1

if source orch/env.sh && ./scripts/lodos-screencap.sh "$OUT" 2>&1 | grep -q "REFUSED"; then
  echo "HEADSUP_REFUSED=1"
else
  echo "ERROR: Expected REFUSED but got success" >&2; exit 1
fi

# Test 2: without notification, should capture
echo "Test 2: clear notification, expect capture..."
"${A[@]}" shell "cmd notification cancel -t LodOS lodos-test" 2>/dev/null
sleep 1

if source orch/env.sh && ./scripts/lodos-screencap.sh "$OUT" >/dev/null; then
  if [[ -f "$OUT" ]] && [[ $(stat -c%s "$OUT") -gt 0 ]]; then
    echo "CLEAN_CAPTURED=1"
  else
    echo "ERROR: Capture file empty or missing" >&2; exit 1
  fi
else
  echo "ERROR: Expected capture but got failure" >&2; exit 1
fi
