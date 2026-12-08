#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*IssueUrlTest*' --tests '*BugReport*' --tests '*RedactorTest*' :app:assembleDebug >/tmp/T117.log 2>&1 || { tail -40 /tmp/T117.log; exit 1; }
cd ..
x=$(ls android/app/build/test-results/testDebugUnitTest/TEST-*IssueUrlTest*.xml | head -1)
n=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' "$x" | head -1 | tr -dc 0-9); e=$(grep -o 'errors="[0-9]*"' "$x" | head -1 | tr -dc 0-9)
echo "tests=$n failures=$f errors=$e"; [ "$n" -ge 4 ] && [ "$f" = 0 ] && [ "$e" = 0 ]
B=android/app/src/main/java/org/lodos/app/bugreport/BugReport.kt
grep -q 'https://github.com/ApoBen/LodOS"' $B
! grep -q 'OWNER/LodOS' $B
grep -q '7000' $B
echo PASS
