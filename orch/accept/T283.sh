#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
source orch/env.sh 2>/dev/null || true
J=android/app/src/main/java/org/lodos/app
f=$(grep -rlE 'object InstallStages|class InstallStages|enum class InstallStage' $J | head -1); [ -n "$f" ] || { echo "no InstallStages"; exit 1; }
for s in 'Sistem indiriliyor' 'Dosyalar açılıyor' 'Masaüstü kuruluyor' 'İlk açılış'; do grep -rq "$s" android/app/src/main/res/values/ || { echo "missing tr string: $s"; exit 1; }; done
ls android/app/src/main/res/values-en/strings.xml >/dev/null || { echo "no values-en"; exit 1; }
grep -rqE 'pmstatus|Status-Fd' $J || { echo "no apt progress parsing"; exit 1; }
grep -qE 'InstallStage|Install.*Stage|progress' $J/DisplayActivity.kt || { echo "DisplayActivity not wired"; exit 1; }
grep -q 'signingConfigs.getByName("debug")' android/app/build.gradle.kts || { echo "signing config changed (R79)"; exit 1; }
(cd android && ./gradlew -q :app:testDebugUnitTest) >/tmp/t283.log 2>&1 || { tail -30 /tmp/t283.log; echo "JVM tests failed"; exit 1; }
grep -rlE 'InstallStage' android/app/src/test >/dev/null || { echo "no InstallStages tests"; exit 1; }
echo PASS
