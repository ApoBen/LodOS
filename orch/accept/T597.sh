#!/bin/bash
# resource: runs ./gradlew (gradle lane)
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
cd android && ./gradlew -q :app:testDebugUnitTest >/tmp/t597.log 2>&1 || { tail -30 /tmp/t597.log; echo FAIL; exit 1; }
echo PASS
