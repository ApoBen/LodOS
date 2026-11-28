#!/bin/bash
set -e; set -o pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS
source orch/env.sh
K=android/app/src/main/java/org/lodos/app/game
[ -f $K/WinePrefixPlan.kt ] || { echo "no WinePrefixPlan.kt"; exit 1; }
grep -q 'WinePrefixPlan' $K/GameLaunch.kt || { echo "GameLaunch not wired"; exit 1; }
grep -q 'guest-hangover-dxvk.sh' $K/WinePrefixPlan.kt || { echo "no dxvk script ref"; exit 1; }
grep -q 'wineboot' android/app/src/test/java/org/lodos/app/game/GameLaunchTest.kt || { echo "GameLaunchTest lacks wineboot check"; exit 1; }
cd android
O=$(./gradlew -q :app:testDebugUnitTest --tests '*WinePrefixPlanTest' --tests '*GameLaunchTest' --tests '*CompatPresetsTest' 2>&1) || { tail -30 <<<"$O"; echo "tests failed"; exit 1; }
R=app/build/test-results/testDebugUnitTest
for c in WinePrefixPlanTest GameLaunchTest CompatPresetsTest; do
  X=$(ls $R/TEST-*$c.xml)
  grep -q 'failures="0"' $X && grep -q 'errors="0"' $X || { echo "$c failures"; exit 1; }
  echo "$c tests=$(grep -ho 'tests="[0-9]*"' $X | head -1 | grep -o '[0-9]*')"
done
n() { grep -ho 'tests="[0-9]*"' $R/TEST-*$1.xml | head -1 | grep -o '[0-9]*'; }
[ "$(n WinePrefixPlanTest)" -ge 6 ] || { echo "need >=6 WinePrefixPlan tests"; exit 1; }
[ "$(n GameLaunchTest)" -ge 13 ] || { echo "need >=13 GameLaunch tests"; exit 1; }
echo PASS
