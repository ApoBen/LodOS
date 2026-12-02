#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
J=android/app/src/main/java/org/lodos/app
grep -rq '1000:1000' $J || { echo "no uid 1000 in app"; exit 1; }
grep -q 'KEY_PROOT_FAST_FSTAT, true' $J/settings/LodosSettings.kt || { echo "fast fstat not default"; exit 1; }
grep -rqE '1000:1000|PROOT_FAST_FSTAT' android/app/src/test || { echo "no JVM test"; exit 1; }
(cd android && timeout 30m ./gradlew -q :app:testDebugUnitTest) || { echo "unit tests fail"; exit 1; }
echo PASS
