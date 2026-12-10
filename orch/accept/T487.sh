#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
(cd android && ./gradlew -q :app:testDebugUnitTest)
grep -rq "quote\|Quote" android/app/src/main/java/org/lodos/app/GameActivity.kt android/app/src/main/java/org/lodos/app/launcher/
echo PASS
