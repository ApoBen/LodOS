#!/bin/bash
# resource: runs ./gradlew (gradle lane)
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
grep -rqi 'systemctl' android/app/src/main android/app/src/test || { echo "FAIL: no systemctl shim reference in app"; exit 1; }
cd android
./gradlew -q :app:testDebugUnitTest >/tmp/t297.log 2>&1 || { tail -30 /tmp/t297.log; echo FAIL; exit 1; }
echo PASS
