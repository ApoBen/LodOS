#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*RedactorTest*' --tests '*BugReport*' :app:assembleDebug >/tmp/T114.log 2>&1 || { tail -40 /tmp/T114.log; exit 1; }
cd ..
x=$(ls android/app/build/test-results/testDebugUnitTest/TEST-*RedactorTest*.xml | head -1)
n=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' "$x" | head -1 | tr -dc 0-9); e=$(grep -o 'errors="[0-9]*"' "$x" | head -1 | tr -dc 0-9)
echo "tests=$n failures=$f errors=$e"; [ "$n" -ge 5 ] && [ "$f" = 0 ] && [ "$e" = 0 ]
B=android/app/src/main/java/org/lodos/app/bugreport
grep -q 'object Redactor' $B/Redactor.kt
grep -q 'Redactor.redact' $B/BugReportCollector.kt
grep -q '\.log\.1' $B/BugReportCollector.kt
echo PASS
