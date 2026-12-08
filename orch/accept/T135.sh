#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
test -s build/turnip/libvulkan_freedreno.so
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*TurnipIcd*' --tests '*DeviceClass*' :app:assembleDebug >/tmp/T135.log 2>&1 || { tail -40 /tmp/T135.log; exit 1; }
cd ..
R=android/app/build/test-results/testDebugUnitTest
x=$(ls $R/TEST-*TurnipIcdTest*.xml | head -1)
n=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9); echo "tests=$n"; [ "$n" -ge 3 ]
grep -q 'failures="0"' "$x" && grep -q 'errors="0"' "$x"
A=$(ls -t android/app/build/outputs/apk/debug/*.apk | head -1)
unzip -l "$A" | grep -q 'lib/arm64-v8a/libvulkan_freedreno.so' || { echo "turnip not in APK"; exit 1; }
grep -q 'VK_ICD_FILENAMES' android/app/src/main/java/org/lodos/app/device/TurnipIcd.kt
echo PASS
