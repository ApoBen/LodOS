#!/bin/bash
# resource: runs ./gradlew (gradle lane)
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
grep -rq 'python3-minimal' android/app/src/main android/app/src/test || { echo FAIL no python3-minimal; exit 1; }
cd android; ./gradlew -q :app:testDebugUnitTest >/tmp/t300.log 2>&1 || { tail -30 /tmp/t300.log; echo FAIL; exit 1; }
echo PASS
