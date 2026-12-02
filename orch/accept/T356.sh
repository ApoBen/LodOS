#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
S=android/app/src/main/java/org/lodos/app/session
T=android/app/src/test/java/org/lodos/app/session/SessionEnvTest.kt
for v in MOZ_ENABLE_WAYLAND MOZ_DISABLE_CONTENT_SANDBOX SAL_USE_VCLPLUGIN; do
  grep -rqE "\b$v=" $S || { echo "$v not in session env"; exit 1; }
  grep -q "$v" $T || { echo "$v not tested"; exit 1; }
done
grep -q 'APP_ENV_TODO' docs/research/app-startup-pc.md && { echo "TODO lines left"; exit 1; }
(cd android && timeout 30m ./gradlew -q :app:testDebugUnitTest) || { echo "unit tests fail"; exit 1; }
echo PASS
