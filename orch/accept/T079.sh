#!/bin/bash
set -e
cd /mnt/SSD/LodOS/android
source ../orch/env.sh
./gradlew -q -Pkotlin.compiler.execution.strategy=in-process testDebugUnitTest assembleDebug 2>&1 | tail -20
n=$(grep -ho '<testcase' app/build/test-results/testDebugUnitTest/TEST-*RootfsSpace*.xml | wc -l)
echo "space tests=$n"; [ "$n" -ge 5 ]
! grep -l '<failure' app/build/test-results/testDebugUnitTest/TEST-*.xml
grep -q 'sizeBytes' app/src/main/java/org/lodos/app/setup/HttpRootfsRepo.kt
grep -qi 'app uses size' ../docs/research/P1-rootfs-release.md
echo PASS
