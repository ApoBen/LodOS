#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*ThermalFps*' --tests '*GameProfile*' --tests '*GameLaunch*' :app:assembleDebug >/tmp/T126.log 2>&1 || { tail -40 /tmp/T126.log; exit 1; }
cd ..
R=android/app/build/test-results/testDebugUnitTest
x=$(ls $R/TEST-*ThermalFpsGovernorTest*.xml | head -1)
n=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' "$x" | head -1 | tr -dc 0-9); e=$(grep -o 'errors="[0-9]*"' "$x" | head -1 | tr -dc 0-9)
echo "tests=$n failures=$f errors=$e"; [ "$n" -ge 7 ] && [ "$f" = 0 ] && [ "$e" = 0 ]
for y in $R/TEST-*GameProfile*.xml $R/TEST-*GameLaunch*.xml; do grep -q 'failures="0"' "$y" && grep -q 'errors="0"' "$y"; done
G=android/app/src/main/java/org/lodos/app/game
! grep -q '^import android' $G/ThermalFpsGovernor.kt || { echo "governor must be pure Kotlin"; exit 1; }
grep -q 'getThermalHeadroom' $G/AndroidThermalSource.kt
grep -q 'LODOS_FPS_AUTO' $G/GameProfileEnv.kt
grep -rq 'LODOS_FPS_AUTO' android/app/src/test/java/org/lodos/app/game/
echo PASS
