#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: LOGOUT_PERSIST=1 QR_STABLE=1' orch/tasks/T655.md || { echo "no RESULT"; exit 1; }
[ -x scripts/phone-steam-logout-test.sh ] || { echo "no test script"; exit 1; }
cd android && timeout 30m ./gradlew -q :app:testDebugUnitTest >/tmp/T655.gradle.log 2>&1 || { tail -20 /tmp/T655.gradle.log; exit 1; }
echo PASS
