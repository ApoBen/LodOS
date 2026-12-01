#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
grep -q 'Exec=' android/app/src/test/java/org/lodos/app/guest/SystemdUserShimTest.kt || { echo FAIL test; exit 1; }
cd android && timeout 900 ./gradlew -q :app:testDebugUnitTest --tests '*SystemdUserShim*' >/tmp/t305.log 2>&1 || { tail -20 /tmp/t305.log; echo FAIL; exit 1; }
echo PASS
