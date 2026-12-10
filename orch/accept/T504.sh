#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -q "^RESULT: EDITOR_OK=1 PRESS_ANIM=1 PERSIST_OK=1" orch/tasks/T504.md || { echo "no RESULT"; exit 1; }
for s in editor pressed; do [ -s docs/screens/T504-$s.png ] || { echo "no $s screenshot"; exit 1; }; done
(cd android && ./gradlew -q :app:assembleDebug >/dev/null 2>&1) || { echo "build fail"; exit 1; }
bash scripts/emu-app-smoke.sh | grep -q "^EMU_SMOKE_OK=1$" || exit 1
echo PASS
