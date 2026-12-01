#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)/android"
A=app/src/main/java/org/lodos/app
grep -qE 'val zeroCopy: Boolean = false' $A/settings/LodosSettings.kt || { echo "no setting field"; exit 1; }
grep -q '"zero_copy"' $A/settings/LodosSettings.kt || { echo "no pref key zero_copy"; exit 1; }
grep -q 'Zero-copy GPU present' $A/settings/SettingsActivity.kt || { echo "no settings UI"; exit 1; }
grep -qE 'zeroCopy *= *settings\.zeroCopy' $A/session/GuestSessionService.kt || { echo "service not wired"; exit 1; }
grep -qE 'zeroCopy: Boolean = false' $A/session/DesktopLaunchPlan.kt || { echo "plan default not false"; exit 1; }
rm -rf app/build/test-results/testDebugUnitTest
O=$(./gradlew -q :app:testDebugUnitTest --tests 'org.lodos.app.session.AhbWsiLaunchTest' --tests 'org.lodos.app.settings.*' --tests 'org.lodos.app.session.DesktopLaunchPlanTest' :app:assembleDebug 2>&1) || { echo "$O" | tail -30; exit 1; }
R=app/build/test-results/testDebugUnitTest
[ -f $R/TEST-org.lodos.app.settings.ZeroCopySettingTest.xml ] || { echo "ZeroCopySettingTest missing"; exit 1; }
N=0; for x in $R/TEST-*.xml; do f=$(grep -o 'failures="[0-9]*"' "$x" | head -1 | tr -dc 0-9); e=$(grep -o 'errors="[0-9]*"' "$x" | head -1 | tr -dc 0-9)
  [ "$f$e" = 00 ] || { echo "fail in $x"; exit 1; }; N=$((N+$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9))); done
echo "tests=$N"; [ $N -ge 8 ] || { echo "too few tests"; exit 1; }
echo PASS
