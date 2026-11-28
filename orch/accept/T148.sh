#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*ImeProtocol*' --tests '*LodosInputConnection*' --tests '*ImeVisibility*' :app:assembleDebug >/tmp/T148.log 2>&1 || { tail -40 /tmp/T148.log; exit 1; }
cd ..
R=android/app/build/test-results/testDebugUnitTest
cnt() { local x; x=$(ls $R/TEST-*$1*.xml | head -1); grep -q 'failures="0"' "$x" && grep -q 'errors="0"' "$x" || { echo "$1 failed"; exit 1; }; grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9; }
a=$(cnt ImeProtocolTest); b=$(cnt LodosInputConnectionTest); c=$(cnt ImeVisibilityTest)
echo "tests proto=$a ic=$b vis=$c"; [ "$a" -ge 6 ] && [ "$b" -ge 4 ] && [ "$c" -ge 3 ]
grep -q 'ğ\|\\u011f' android/app/src/test/java/org/lodos/app/input/ImeProtocolTest.kt
grep -q 'onCreateInputConnection' android/app/src/main/java/org/lodos/app/DisplayActivity.kt
grep -q 'ime.sock' docs/design/ime-bridge.md
echo PASS
