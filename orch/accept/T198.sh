#!/bin/bash
set -e; set -o pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS
source orch/env.sh
grep -q 'launcherFor' android/app/src/main/java/org/lodos/app/compat/CompatPresets.kt || { echo "no launcherFor"; exit 1; }
grep -q 'launcherFor' android/app/src/main/java/org/lodos/app/game/GameLaunch.kt || { echo "GameLaunch not wired"; exit 1; }
grep -q '/usr/bin/wine' android/app/src/test/java/org/lodos/app/game/GameLaunchTest.kt || { echo "test lacks hangover wine path"; exit 1; }
cd android
O=$(./gradlew -q :app:testDebugUnitTest --tests '*GameLaunchTest' --tests '*CompatPresetsTest' 2>&1) || { tail -30 <<<"$O"; echo "tests failed"; exit 1; }
for c in GameLaunchTest CompatPresetsTest; do
  X=$(ls app/build/test-results/testDebugUnitTest/TEST-*$c.xml)
  grep -q 'failures="0"' $X && grep -q 'errors="0"' $X || { echo "$c failures"; exit 1; }
  echo "$c tests=$(grep -ho 'tests="[0-9]*"' $X | head -1 | grep -o '[0-9]*')"
done
T=$(grep -ho 'tests="[0-9]*"' app/build/test-results/testDebugUnitTest/TEST-*GameLaunchTest.xml | head -1 | grep -o '[0-9]*')
[ "${T:-0}" -ge 11 ] || { echo "need >=11 GameLaunch tests (6 old + 5 new)"; exit 1; }
echo PASS
