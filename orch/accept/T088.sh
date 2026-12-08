#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*LaunchRouterTest*' :app:assembleDebug >/tmp/T088.log 2>&1 || { tail -40 /tmp/T088.log; exit 1; }
cd ..
x=$(ls android/app/build/test-results/testDebugUnitTest/TEST-*LaunchRouterTest*.xml | head -1)
n=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' "$x" | head -1 | tr -dc 0-9)
echo "router tests=$n failures=$f"; [ "$n" -ge 5 ] && [ "$f" = 0 ]
grep -q 'LaunchRouter' android/app/src/main/java/org/lodos/app/MainActivity.kt
! grep -qE '^import android' android/app/src/main/java/org/lodos/app/LaunchRouter.kt
echo PASS
