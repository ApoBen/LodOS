#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*DriverImportTest*' --tests '*GuestGpuEnvTest*' :app:assembleDebug >/tmp/T185.log 2>&1 || { tail -40 /tmp/T185.log; exit 1; }
cd ..
R=android/app/build/test-results/testDebugUnitTest
for c in DriverImportTest GuestGpuEnvTest; do
 x=$(ls $R/TEST-*$c.xml | head -1); n=$(grep -o 'tests="[0-9]*"' "$x"|head -1|tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' "$x"|head -1|tr -dc 0-9); e=$(grep -o 'errors="[0-9]*"' "$x"|head -1|tr -dc 0-9)
 echo "$c tests=$n failures=$f errors=$e"; [ "$f" = 0 ] && [ "$e" = 0 ]
done
x=$(ls $R/TEST-*DriverImportTest.xml|head -1); [ "$(grep -o 'tests="[0-9]*"' "$x"|head -1|tr -dc 0-9)" -ge 6 ]
D=android/app/src/main/java/org/lodos/app/device/DriverImport.kt
! grep -qE '^import android' $D
grep -q '183' $D
grep -rq 'ACTION_OPEN_DOCUMENT\|OpenDocument' android/app/src/main/java/org/lodos/app/settings/
grep -rq 'gpu/panvk' android/app/src/main/java/org/lodos/app/settings/
echo PASS
