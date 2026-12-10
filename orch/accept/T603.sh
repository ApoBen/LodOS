#!/bin/bash
cd "$(dirname "$0")/../.."
for k in ROOT_CAUSE_A FIX_A ROOT_CAUSE_B FIX_B; do grep -q "^$k:" orch/tasks/T603.md || { echo "missing $k"; exit 1; }; done
source orch/env.sh
(cd android && ./gradlew -q :app:assembleDebug 2>&1 | grep -E "error|FAIL" | head -20; exit ${PIPESTATUS[0]}) || exit 1
echo PASS
