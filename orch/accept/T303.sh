#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
f=$(find android/app/src/main -name 'SystemdUserShim.kt'); test -n "$f" || { echo FAIL kt; exit 1; }
grep -q 'SystemdUserShim' android/app/src/main/java/org/lodos/app/session/GuestSessionService.kt || { echo FAIL hook; exit 1; }
cd android && timeout 900 ./gradlew -q :app:testDebugUnitTest --tests '*SystemdUserShim*' >/tmp/t303.log 2>&1 || { tail -20 /tmp/t303.log; echo FAIL; exit 1; }
echo PASS
