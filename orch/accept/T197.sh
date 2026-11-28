#!/bin/bash
set -e; set -o pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS
source orch/env.sh
K=android/app/src/main/java/org/lodos/app/compat/CompatPresets.kt
grep -q 'hangover-arm64ec' "$K" && grep -q 'libarm64ecfex.dll' "$K" || { echo "runtime not implemented"; exit 1; }
cd android
O=$(./gradlew -q :app:testDebugUnitTest --tests '*CompatPresetsTest' --tests '*GameLaunch*' --tests '*GameProfileEnv*' 2>&1) || { tail -30 <<<"$O"; echo "tests failed"; exit 1; }
X=$(ls app/build/test-results/testDebugUnitTest/TEST-*CompatPresetsTest.xml)
T=$(grep -ho 'tests="[0-9]*"' $X | head -1 | grep -o '[0-9]*'); echo "tests=$T"
[ "${T:-0}" -ge 13 ] || { echo "need >=13 tests (8 old + 5 new)"; exit 1; }
grep -q 'failures="0"' $X && grep -q 'errors="0"' $X
echo PASS
