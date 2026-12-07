#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
S=android/app/src/main/java/org/lodos/app/settings/LodosSettings.kt
grep -qE 'fastRunner: Boolean = false' $S || { echo "fastRunner default missing"; exit 1; }
grep -qE 'getBoolean\(KEY_FAST_RUNNER, *false\)' $S || { echo "pref default not false"; exit 1; }
grep -rqE 'GuestRunner\.TAWCROOT' android/app/src/main/java --include=*.kt --exclude=GuestLaunch.kt || { echo "runner not wired outside GuestLaunch"; exit 1; }
grep -rlE 'fastRunner|FAST_RUNNER' android/app/src/test | grep -q . || { echo "no JVM test"; exit 1; }
git diff --quiet HEAD -- android/app/build.gradle.kts || ! git diff HEAD -- android/app/build.gradle.kts | grep -q signingConfig || { echo "signingConfig touched"; exit 1; }
cd android && O=$(timeout 40m ./gradlew --no-daemon -q :app:testDebugUnitTest :app:assembleDebug 2>&1) || { tail -40 <<<"$O"; exit 1; }
echo PASS
