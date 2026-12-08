#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
./gradlew -q :app:testDebugUnitTest --tests 'org.lodos.app.game.*' >/tmp/T082.log 2>&1 || { tail -30 /tmp/T082.log; exit 1; }
n=$(grep -ho '<testcase' app/build/test-results/testDebugUnitTest/TEST-org.lodos.app.game.*.xml | wc -l)
echo "game tests=$n"; [ "$n" -ge 6 ]
! grep -l '<failure' app/build/test-results/testDebugUnitTest/TEST-org.lodos.app.game.*.xml
./gradlew -q :app:assembleDebug >/tmp/T082.asm.log 2>&1 || { tail -20 /tmp/T082.asm.log; exit 1; }
echo PASS
