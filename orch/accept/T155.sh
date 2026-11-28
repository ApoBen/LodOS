#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
S=android/app/src/main/java/org/lodos/app
test -f $S/input/KeyboardMode.kt
! grep -q '^import android' $S/input/KeyboardMode.kt || { echo "KeyboardMode must be pure"; exit 1; }
grep -q 'LODOS_OSK' $S/input/KeyboardMode.kt
grep -q 'KeyboardMode' $S/settings/SettingsEnv.kt
grep -q 'KeyboardMode' $S/settings/SettingsActivity.kt
grep -q 'KeyboardMode' $S/DisplayActivity.kt
grep -qi 'keyboard mode' docs/design/ime-bridge.md
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*KeyboardMode*' --tests '*ImeProtocol*' --tests '*ImeSession*' :app:assembleDebug >/tmp/T155.log 2>&1 || { tail -40 /tmp/T155.log; exit 1; }
cd ..
R=android/app/build/test-results/testDebugUnitTest
cnt() { local x; x=$(ls $R/TEST-*$1*.xml | head -1); grep -q 'failures="0"' "$x" && grep -q 'errors="0"' "$x" || { echo "$1 failed"; exit 1; }; grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9; }
a=$(cnt KeyboardModeTest); b=$(cnt ImeProtocolTest); c=$(cnt ImeSessionTest)
echo "tests km=$a proto=$b session=$c"; [ "$a" -ge 5 ] && [ "$b" -ge 9 ] && [ "$c" -ge 8 ]
echo PASS
