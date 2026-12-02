#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
F=android/app/src/main/java/org/lodos/app/guest/GuestLaunch.kt
T=android/app/src/test/java/org/lodos/app/guest/GuestLaunchTest.kt
grep -q 'TAWCROOT' $F && grep -q 'libtawcroot.so' $F || { echo "no tawcroot runner"; exit 1; }
grep -q 'TAWCROOT' $T || { echo "no tawcroot test"; exit 1; }
git diff HEAD -- android/app/build.gradle.kts | grep -qi signing && { echo "signing touched (R79)"; exit 1; }
cd android && O=$(./gradlew --no-daemon -q testDebugUnitTest --tests 'org.lodos.app.guest.GuestLaunchTest' 2>&1) || { tail -30 <<<"$O"; echo "tests fail"; exit 1; }
R=app/build/test-results/testDebugUnitTest/TEST-org.lodos.app.guest.GuestLaunchTest.xml
[ -f $R ] || { echo "no result xml"; exit 1; }
grep -qiE 'testcase name="[^"]*tawcroot' $R || { echo "no tawcroot testcase ran"; exit 1; }
grep -q '<failure' $R && { echo "failures"; exit 1; }
echo PASS
