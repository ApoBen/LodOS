#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -rq 'fc-cache -f' android/app/src/main/java || { echo "no fc-cache step"; exit 1; }
grep -rq 'fc-cache.stamp' android/app/src/main/java || { echo "no stamp guard"; exit 1; }
grep -rq 'fc-cache' android/app/src/test || { echo "no test"; exit 1; }
cd android && O=$(./gradlew -q testDebugUnitTest 2>&1) || { tail -40 <<<"$O"; exit 1; }
echo PASS
