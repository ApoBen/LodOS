#!/bin/bash
set -e; set -o pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS/android
F=app/src/main/java/org/lodos/app/device/DriverIndex.kt; [ -f $F ] || { echo "no $F"; exit 1; }
grep -q 'fun parse' $F && grep -q 'fun pick' $F || { echo "api"; exit 1; }
for k in lib_sha256 source_commit schema; do grep -q "$k" $F || { echo "key $k not handled"; exit 1; }; done
rm -rf app/build/test-results/testDebugUnitTest
O=$(./gradlew -q :app:testDebugUnitTest --tests 'org.lodos.app.device.DriverIndexTest' 2>&1) || { echo "$O" | tail -30; exit 1; }
x=app/build/test-results/testDebugUnitTest/TEST-org.lodos.app.device.DriverIndexTest.xml
t=$(grep -o 'tests="[0-9]*"' $x | head -1 | tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' $x | head -1 | tr -dc 0-9)
echo "tests=$t failures=$f"; [ "$f" = 0 ] && [ "$t" -ge 6 ] || exit 1
echo PASS
