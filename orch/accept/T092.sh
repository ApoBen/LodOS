#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*GuestLogTailTest*' :app:assembleDebug >/tmp/T092.log 2>&1 || { tail -40 /tmp/T092.log; exit 1; }
cd ..
x=$(ls android/app/build/test-results/testDebugUnitTest/TEST-*GuestLogTailTest*.xml | head -1)
n=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' "$x" | head -1 | tr -dc 0-9)
echo "tests=$n failures=$f"; [ "$n" -ge 4 ] && [ "$f" = 0 ]
g=$(grep -rl 'object GuestLogTail\|class GuestLogTail' android/app/src/main/java/org/lodos/app/bugreport | head -1)
test -n "$g"; ! grep -qE '^import android' "$g"
grep -q 'GuestLogTail' android/app/src/main/java/org/lodos/app/bugreport/BugReportCollector.kt
echo PASS
