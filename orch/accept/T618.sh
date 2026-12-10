#!/bin/bash
cd "$(git rev-parse --show-toplevel)"
! grep -q '"n/a"' android/app/src/main/java/org/lodos/app/hud/PerformanceHudView.kt || { echo "n/a still rendered"; exit 1; }
grep -q "^RESULT: MANGOHUD_VISIBLE=1 NA_FIELDS=0" orch/tasks/T618.md || { echo "no RESULT"; exit 1; }
[ -s docs/screens/T618-mangohud.png ] || { echo "no screenshot"; exit 1; }
source orch/env.sh; (cd android && ./gradlew -q :app:assembleDebug >/dev/null 2>&1) || { echo "build fail"; exit 1; }
echo PASS
