#!/bin/bash
cd "$(git rev-parse --show-toplevel)"
grep -qE "^(ROOT_CAUSE|FINDING):" orch/tasks/T610.md || { echo "no ROOT_CAUSE/FINDING"; exit 1; }
source orch/env.sh
(cd android && ./gradlew -q :app:assembleDebug >/dev/null 2>&1) || { echo "build fail"; exit 1; }
bash scripts/emu-app-smoke.sh | grep -q "^EMU_SMOKE_OK=1$" || exit 1
echo PASS
