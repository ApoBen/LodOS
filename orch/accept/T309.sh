#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
cd android && timeout 900 ./gradlew -q :app:testDebugUnitTest --tests '*SystemdUserShim*' >/tmp/t309.log 2>&1 || { tail -20 /tmp/t309.log; echo FAIL; exit 1; }
cd ..; grep -rq 'SystemdUserShim' android/app/src/main/java/org/lodos/app/session android/app/src/main/java/org/lodos/app/setup || { echo FAIL not wired; exit 1; }
echo PASS
