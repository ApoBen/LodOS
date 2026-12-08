#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*FpsAuto*' --tests '*ThermalFps*' --tests '*GameProfile*' --tests '*GameLaunch*' --tests '*GuestLaunch*' :app:assembleDebug >/tmp/T129.log 2>&1 || { tail -40 /tmp/T129.log; exit 1; }
cd ..
R=android/app/build/test-results/testDebugUnitTest
x=$(ls $R/TEST-*FpsAutoControllerTest*.xml | head -1)
n=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' "$x" | head -1 | tr -dc 0-9); e=$(grep -o 'errors="[0-9]*"' "$x" | head -1 | tr -dc 0-9)
echo "tests=$n failures=$f errors=$e"; [ "$n" -ge 5 ] && [ "$f" = 0 ] && [ "$e" = 0 ]
for y in $R/TEST-*GameProfile*.xml $R/TEST-*GameLaunch*.xml $R/TEST-*GuestLaunch*.xml $R/TEST-*ThermalFps*.xml; do grep -q 'failures="0"' "$y" && grep -q 'errors="0"' "$y"; done
G=android/app/src/main/java/org/lodos/app/game
! grep -q '^import android' $G/FpsAutoController.kt || { echo "controller must be pure Kotlin"; exit 1; }
grep -q 'FpsAutoController' android/app/src/main/java/org/lodos/app/session/GuestSessionService.kt
grep -rq 'LODOS_FG_FPS_FILE' android/app/src/main/java/org/lodos/app/
grep -rq 'LODOS_FG_FPS_FILE' android/app/src/test/java/org/lodos/app/
echo PASS
