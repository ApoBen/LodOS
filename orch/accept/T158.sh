#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
S=android/app/src/main/java/org/lodos/app
test -f $S/input/KeyboardLayout.kt
! grep -q '^import android' $S/input/KeyboardLayout.kt || { echo "KeyboardLayout must be pure"; exit 1; }
grep -q 'XKB_DEFAULT_LAYOUT' $S/input/KeyboardLayout.kt
grep -q 'KeyboardLayout' $S/settings/SettingsEnv.kt
grep -q 'KeyboardLayout' $S/settings/SettingsActivity.kt
grep -qi 'hardware keyboard layout' docs/design/ime-bridge.md
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*KeyboardLayout*' --tests '*KeyboardMode*' --tests '*SettingsEnv*' :app:assembleDebug >/tmp/T158.log 2>&1 || { tail -40 /tmp/T158.log; exit 1; }
cd ..
R=android/app/build/test-results/testDebugUnitTest
cnt() { local x; x=$(ls $R/TEST-*$1*.xml | head -1); grep -q 'failures="0"' "$x" && grep -q 'errors="0"' "$x" || { echo "$1 failed"; exit 1; }; grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9; }
a=$(cnt KeyboardLayoutTest); b=$(cnt KeyboardModeTest)
echo "tests layout=$a mode=$b"; [ "$a" -ge 6 ] && [ "$b" -ge 5 ]
echo PASS
