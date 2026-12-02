#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
grep -rqE 'Tracker3' android/app/src/main/java/org/lodos/app/ || { echo "no Tracker3 in app"; exit 1; }
grep -rqE 'LocalSearch3' android/app/src/main/java/org/lodos/app/ || { echo "no LocalSearch3 in app"; exit 1; }
T=android/app/src/test/java/org/lodos/app/DesktopAppsScriptTest.kt
[ -f $T ] || { echo "no test"; exit 1; }
grep -q 'Tracker3' $T && grep -q 'LocalSearch3' $T || { echo "test does not check both"; exit 1; }
source orch/env.sh >/dev/null 2>&1 || true
cd android && O=$(timeout 30m ./gradlew -q testDebugUnitTest --tests "*DesktopAppsScriptTest*" 2>&1) || { tail -40 <<<"$O"; echo "tests fail"; exit 1; }
O=$(timeout 30m ./gradlew -q assembleDebug 2>&1) || { tail -30 <<<"$O"; echo "build fail"; exit 1; }
echo PASS
