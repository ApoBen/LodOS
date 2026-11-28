#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*GuestGpuEnv*' --tests '*GuestLaunch*' --tests '*TurnipIcd*' :app:assembleDebug >/tmp/T145.log 2>&1 || { tail -40 /tmp/T145.log; exit 1; }
cd ..
R=android/app/build/test-results/testDebugUnitTest
x=$(ls $R/TEST-*GuestGpuEnvTest*.xml | head -1)
n=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9)
echo "tests=$n"; [ "$n" -ge 5 ]
for y in $R/TEST-*GuestGpuEnv*.xml $R/TEST-*GuestLaunch*.xml; do grep -q 'failures="0"' "$y" && grep -q 'errors="0"' "$y"; done
grep -q 'GuestGpuEnv' android/app/src/main/java/org/lodos/app/guest/GuestLaunch.kt
grep -q 'kgsl-3d0' android/app/src/main/java/org/lodos/app/device/GuestGpuEnv.kt
echo PASS
