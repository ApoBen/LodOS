#!/bin/bash
set -e; set -o pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS
source orch/env.sh
K=android/app/src/main/java/org/lodos/app/report/BugReport.kt
[ -f $K ] || { echo "no BugReport.kt"; exit 1; }
grep -q 'fun redact' $K || { echo "no redact"; exit 1; }
grep -rq 'BugReport' android/app/src/main/java/org/lodos/app/settings/ || { echo "not wired in settings"; exit 1; }
grep -rq 'ACTION_SEND' android/app/src/main/java || { echo "no share intent"; exit 1; }
cd android
O=$(./gradlew -q :app:testDebugUnitTest --tests '*BugReportTest' :app:assembleDebug 2>&1) || { tail -30 <<<"$O"; echo "build/tests failed"; exit 1; }
X=$(ls app/build/test-results/testDebugUnitTest/TEST-*BugReportTest.xml)
grep -q 'failures="0"' $X && grep -q 'errors="0"' $X || { echo "failures"; exit 1; }
N=$(grep -ho 'tests="[0-9]*"' $X | head -1 | grep -o '[0-9]*'); echo "BugReportTest tests=$N"; [ "$N" -ge 6 ] || { echo "need >=6"; exit 1; }
echo PASS
