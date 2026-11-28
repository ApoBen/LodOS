#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*GuestGpuEnvTest*' --tests '*DeviceClassTest*' :app:assembleDebug >/tmp/T183.log 2>&1 || { tail -40 /tmp/T183.log; exit 1; }
cd ..
R=android/app/build/test-results/testDebugUnitTest
for c in GuestGpuEnvTest DeviceClassTest; do
 x=$(ls $R/TEST-*$c.xml | head -1); n=$(grep -o 'tests="[0-9]*"' "$x"|head -1|tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' "$x"|head -1|tr -dc 0-9); e=$(grep -o 'errors="[0-9]*"' "$x"|head -1|tr -dc 0-9)
 echo "$c tests=$n failures=$f errors=$e"; [ "$f" = 0 ] && [ "$e" = 0 ]
done
x=$(ls $R/TEST-*GuestGpuEnvTest.xml|head -1); [ "$(grep -o 'tests="[0-9]*"' "$x"|head -1|tr -dc 0-9)" -ge 6 ]
G=android/app/src/main/java/org/lodos/app/device/GuestGpuEnv.kt
grep -q '"panvk"' $G && grep -q '/dev/mali0' $G && grep -q '/opt/lodos-gpu/panvk' $G
! grep -qE '^import android' $G
grep -q '"panvk"' android/app/src/main/java/org/lodos/app/device/DeviceClass.kt
echo PASS
