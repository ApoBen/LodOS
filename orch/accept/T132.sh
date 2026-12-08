#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*DeviceClass*' --tests '*GameProfile*' --tests '*FpsAuto*' :app:assembleDebug >/tmp/T132.log 2>&1 || { tail -40 /tmp/T132.log; exit 1; }
cd ..
R=android/app/build/test-results/testDebugUnitTest
x=$(ls $R/TEST-*DeviceClassTest*.xml | head -1)
n=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' "$x" | head -1 | tr -dc 0-9); e=$(grep -o 'errors="[0-9]*"' "$x" | head -1 | tr -dc 0-9)
echo "tests=$n failures=$f errors=$e"; [ "$n" -ge 5 ] && [ "$f" = 0 ] && [ "$e" = 0 ]
for y in $R/TEST-*GameProfile*.xml $R/TEST-*FpsAuto*.xml; do grep -q 'failures="0"' "$y" && grep -q 'errors="0"' "$y"; done
D=android/app/src/main/java/org/lodos/app/device
! grep -q '^import android' $D/DeviceClass.kt || { echo "DeviceClass must be pure Kotlin"; exit 1; }
grep -rl 'LODOS_GPU_DRIVER' android/app/src/main/java/org/lodos/app/ | grep -vq '/device/DeviceClass.kt' || { echo "LODOS_GPU_DRIVER not wired into env"; exit 1; }
grep -rq 'LODOS_UI' android/app/src/main/java/org/lodos/app/
grep -q 'turnip' android/app/src/test/java/org/lodos/app/device/DeviceClassTest.kt
echo PASS
