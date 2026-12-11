#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: NONBLOCKING=1 TESTS=1' orch/tasks/T666.md || { echo "no RESULT"; exit 1; }
grep -q 'fun purgeScript' android/app/src/main/java/org/lodos/app/guest/RetiredApps.kt || exit 1
cd android && timeout 30m ./gradlew -q :app:testDebugUnitTest --tests '*RetiredApps*' >/tmp/T666.log 2>&1 || { tail -20 /tmp/T666.log; exit 1; }
echo PASS
