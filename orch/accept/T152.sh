#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*ImeSession*' --tests '*ImeProtocol*' --tests '*LodosInputConnection*' :app:assembleDebug >/tmp/T152.log 2>&1 || { tail -40 /tmp/T152.log; exit 1; }
cd ..
R=android/app/build/test-results/testDebugUnitTest
cnt() { local x; x=$(ls $R/TEST-*$1*.xml | head -1); grep -q 'failures="0"' "$x" && grep -q 'errors="0"' "$x" || { echo "$1 failed"; exit 1; }; grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9; }
a=$(cnt ImeSessionTest); b=$(cnt ImeProtocolTest); c=$(cnt LodosInputConnectionTest)
echo "tests session=$a proto=$b ic=$c"; [ "$a" -ge 6 ] && [ "$b" -ge 6 ] && [ "$c" -ge 4 ]
S=android/app/src/main/java/org/lodos/app
grep -q 'LocalServerSocket' $S/input/ImeSocketServer.kt
grep -q 'ime.sock' $S/input/ImeSocketServer.kt $S/DisplayActivity.kt
grep -q 'showSoftInput' $S/DisplayActivity.kt
! grep -q 'IME message' $S/DisplayActivity.kt || { echo "Log.d sink still present"; exit 1; }
grep -q 'deleteUtf16' $S/input/ImeSession.kt
! grep -q '^import android' $S/input/ImeSession.kt || { echo "ImeSession must be pure"; exit 1; }
grep -qi 'transport' docs/design/ime-bridge.md
echo PASS
