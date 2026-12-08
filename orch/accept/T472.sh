#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
(cd android && ./gradlew -q :app:testDebugUnitTest)
grep -q "uiMode" android/app/src/main/AndroidManifest.xml
grep -rq "lodos-complete" android/app/src/main/java
! grep -n "\"lodos-hades\"" android/app/src/main/java/org/lodos/app/GameActivity.kt
bash orch/accept/T460.sh | tail -3
echo PASS
