#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*GameProfile*' --tests '*FpsAuto*' :app:assembleDebug >/tmp/T133.log 2>&1 || { tail -40 /tmp/T133.log; exit 1; }
cd ..
R=android/app/build/test-results/testDebugUnitTest
x=$(ls $R/TEST-*GameProfileFpsCapTest*.xml | head -1)
n=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9)
echo "tests=$n"; [ "$n" -ge 3 ]
for y in $R/TEST-*GameProfile*.xml $R/TEST-*FpsAuto*.xml; do grep -q 'failures="0"' "$y" && grep -q 'errors="0"' "$y"; done
grep -q 'LODOS_FG_FPS_CAP' android/app/src/main/java/org/lodos/app/game/GameProfileEnv.kt
echo PASS
