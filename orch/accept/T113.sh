#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*DaemonLogsTest*' --tests '*BugReport*' :app:assembleDebug >/tmp/T113.log 2>&1 || { tail -40 /tmp/T113.log; exit 1; }
cd ..
x=$(ls android/app/build/test-results/testDebugUnitTest/TEST-*DaemonLogsTest*.xml | head -1)
n=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' "$x" | head -1 | tr -dc 0-9); e=$(grep -o 'errors="[0-9]*"' "$x" | head -1 | tr -dc 0-9)
echo "tests=$n failures=$f errors=$e"; [ "$n" -ge 4 ] && [ "$f" = 0 ] && [ "$e" = 0 ]
S=android/app/src/main/java
grep -q 'object DaemonLogs' $S/org/lodos/app/logs/DaemonLogs.kt
if grep -rnE 'File\(cacheDir, *"[^"]*\.log"\)' $S; then echo "cacheDir log redirects remain"; exit 1; fi
grep -rq 'DaemonLogs.forContext' $S/org/lodos/app/DisplayActivity.kt
echo PASS
