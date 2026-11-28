#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
A=android/app/src/main/java/org/lodos/app/settings/SettingsActivity.kt
grep -q 'onSaveInstanceState' $A || { echo "no onSaveInstanceState"; exit 1; }
grep -q 'pending_panvk_lib' -r android/app/src/main/java || { echo "no state key"; exit 1; }
T=android/app/src/test/java/org/lodos/app/settings/DriverImportStateTest.kt
[ -f $T ] || { echo "no test"; exit 1; }
cd android
O=$(timeout 20m ./gradlew -q :app:testDebugUnitTest --tests 'org.lodos.app.settings.DriverImportStateTest' --tests 'org.lodos.app.device.DriverImportTest' 2>&1) || { tail -40 <<<"$O"; echo "gradle fail"; exit 1; }
for c in settings.DriverImportStateTest device.DriverImportTest; do
  X=app/build/test-results/testDebugUnitTest/TEST-org.lodos.app.$c.xml
  [ -f $X ] || { echo "no result $c"; exit 1; }
  n=$(grep -o 'tests="[0-9]*"' $X | head -1 | tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' $X | head -1 | tr -dc 0-9)
  echo "$c tests=$n failures=$f"; [ "$f" = 0 ] || exit 1
done
n=$(grep -o 'tests="[0-9]*"' app/build/test-results/testDebugUnitTest/TEST-org.lodos.app.settings.DriverImportStateTest.xml | head -1 | tr -dc 0-9)
[ "$n" -ge 3 ] || { echo "too few tests"; exit 1; }
timeout 20m ./gradlew -q :app:assembleDebug >/dev/null 2>&1 || { echo "assemble fail"; exit 1; }
echo PASS
