#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)/android"
grep -rq 'LODOS_AHB_WSI_SOCK' app/src/main/java/org/lodos/app/session/ || { echo "no env in session/"; exit 1; }
grep -rq 'ahb-wsi.sock' app/src/main/java/org/lodos/app/session/ || { echo "no sock path"; exit 1; }
T=app/src/test/java/org/lodos/app/session/AhbWsiLaunchTest.kt; [ -f $T ] || { echo "no $T"; exit 1; }
grep -q 'LODOS_ZERO_COPY' $T || { echo "test lacks zero-copy case"; exit 1; }
rm -rf app/build/test-results/testDebugUnitTest
O=$(./gradlew -q :app:testDebugUnitTest 2>&1) || { echo "$O" | tail -30; exit 1; }
x=app/build/test-results/testDebugUnitTest/TEST-org.lodos.app.session.AhbWsiLaunchTest.xml; [ -f $x ] || { echo "no result xml"; exit 1; }
t=$(grep -o 'tests="[0-9]*"' $x | head -1 | tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' $x | head -1 | tr -dc 0-9)
echo "tests=$t failures=$f"; [ "$f" = 0 ] && [ "$t" -ge 4 ] || exit 1
echo PASS
