#!/bin/bash
set -e
cd /mnt/SSD/LodOS/android
source ../orch/env.sh
ls app/src/main/java/org/lodos/app/compat/CompatPresets.kt >/dev/null
./gradlew -q -Pkotlin.compiler.execution.strategy=in-process testDebugUnitTest assembleDebug 2>&1 | tail -20
n=$(grep -ho '<testcase' app/build/test-results/testDebugUnitTest/TEST-*CompatPresets*.xml | wc -l)
echo "compat tests=$n"; [ "$n" -ge 6 ]
! grep -l '<failure' app/build/test-results/testDebugUnitTest/TEST-*.xml
apk=$(ls -t app/build/outputs/apk/debug/*.apk | head -1)
unzip -l "$apk" | grep -q 'assets/.*presets.json'
grep -qi 'presets loader' ../docs/research/P2-compat-presets.md
echo PASS
