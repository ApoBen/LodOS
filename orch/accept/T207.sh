#!/bin/bash
set -e; set -o pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS/android
A=app/src/main/java/org/lodos/app
[ ! -e $A/report ] || { echo "report/ pkg still exists"; exit 1; }
[ ! -e app/src/test/java/org/lodos/app/report ] || { echo "report/ tests still exist"; exit 1; }
! grep -rq 'org\.lodos\.app\.report\b' app/src || { echo "refs to org.lodos.app.report remain"; grep -rn 'org\.lodos\.app\.report\b' app/src | head; exit 1; }
! grep -q '\.report\.ReportFileProvider"' app/src/main/AndroidManifest.xml || { echo "old provider in manifest"; exit 1; }
[ "$(grep -c 'android.support.FILE_PROVIDER_PATHS\|<provider' app/src/main/AndroidManifest.xml)" -ge 1 ]
grep -q 'bugreport' $A/settings/SettingsActivity.kt || { echo "settings not using bugreport"; exit 1; }
rm -rf app/build/test-results/testDebugUnitTest
O=$(./gradlew -q :app:testDebugUnitTest --tests 'org.lodos.app.bugreport.*' :app:assembleDebug 2>&1) || { echo "$O" | tail -30; exit 1; }
N=0; for x in app/build/test-results/testDebugUnitTest/TEST-org.lodos.app.bugreport.*.xml; do
  t=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' "$x" | head -1 | tr -dc 0-9)
  [ "$f" = 0 ] || { echo "fail in $x"; exit 1; }; N=$((N+t)); done
echo "bugreport tests=$N"; [ $N -ge 26 ] || { echo "too few tests (<26: 22 existing + ported report tests)"; exit 1; }
echo PASS
