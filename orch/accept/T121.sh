#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*GameProfile*' --tests '*GameLaunch*' :app:assembleDebug >/tmp/T121.log 2>&1 || { tail -40 /tmp/T121.log; exit 1; }
cd ..
R=android/app/build/test-results/testDebugUnitTest
x=$(ls $R/TEST-*GameProfileFgTest*.xml | head -1)
n=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' "$x" | head -1 | tr -dc 0-9); e=$(grep -o 'errors="[0-9]*"' "$x" | head -1 | tr -dc 0-9)
echo "tests=$n failures=$f errors=$e"; [ "$n" -ge 5 ] && [ "$f" = 0 ] && [ "$e" = 0 ]
for y in $R/TEST-*GameProfileTest*.xml $R/TEST-*GameLaunchTest*.xml; do grep -q 'failures="0"' "$y" && grep -q 'errors="0"' "$y"; done
E=android/app/src/main/java/org/lodos/app/game/GameProfileEnv.kt
for k in LODOS_FG_SHARPNESS LODOS_FG_MODE LODOS_FG_FRAMEGEN; do grep -q "$k" $E; done
echo PASS
