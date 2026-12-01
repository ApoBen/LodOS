#!/bin/bash
# resource: runs ./gradlew (gradle lane)
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)/android"
./gradlew -q :app:testDebugUnitTest :app:assembleDebug >/tmp/t287.log 2>&1 || { tail -30 /tmp/t287.log; echo FAIL; exit 1; }
echo PASS
