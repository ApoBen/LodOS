#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*CompositorIni*' --tests '*DeviceClass*' :app:assembleDebug >/tmp/T138.log 2>&1 || { tail -40 /tmp/T138.log; exit 1; }
cd ..
R=android/app/build/test-results/testDebugUnitTest
x=$(ls $R/TEST-*CompositorIniTest*.xml | head -1)
n=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9)
echo "tests=$n"; [ "$n" -ge 5 ]
for y in $R/TEST-*CompositorIni*.xml $R/TEST-*DeviceClass*.xml; do grep -q 'failures="0"' "$y" && grep -q 'errors="0"' "$y"; done
P=android/app/src/main/java/org/lodos/app/ProbeActivity.kt
! grep -q 'mode=1080x2400' "$P" || { echo "hardcoded mode still in ProbeActivity"; exit 1; }
grep -q 'CompositorIni' "$P"
echo PASS
