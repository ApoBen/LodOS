#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: ICONS_MISSING=0 SHOT=1' orch/tasks/T659.md || { echo "no RESULT"; exit 1; }
[ -s docs/screens/T659-grid.png ] && [ -x scripts/phone-icon-check.sh ] || exit 1
ANDROID_SERIAL=emulator-5554 timeout 10m bash scripts/phone-icon-check.sh 2>&1 | tail -3 | grep -q 'ICONS_MISSING=0' || exit 1
echo PASS
