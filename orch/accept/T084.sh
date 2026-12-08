#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
[ -f android/app/src/main/java/org/lodos/app/game/GameLaunch.kt ]
grep -q 'GuestLaunch' android/app/src/main/java/org/lodos/app/game/GameLaunch.kt || { echo "GameLaunch must reuse GuestLaunch"; exit 1; }
cd android
./gradlew -q :app:testDebugUnitTest --tests 'org.lodos.app.game.*' >/tmp/T084.log 2>&1 || { tail -30 /tmp/T084.log; exit 1; }
x=app/build/test-results/testDebugUnitTest/TEST-org.lodos.app.game.GameLaunchTest.xml
[ -f $x ] || { echo "no GameLaunchTest results"; exit 1; }
n=$(grep -o '<testcase' $x | wc -l); echo "gamelaunch tests=$n"; [ "$n" -ge 5 ]
! grep -l '<failure' app/build/test-results/testDebugUnitTest/TEST-org.lodos.app.game.*.xml
./gradlew -q :app:assembleDebug >/tmp/T084.asm.log 2>&1 || { tail -20 /tmp/T084.asm.log; exit 1; }
echo PASS
