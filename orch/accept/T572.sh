#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -q '^ROOT_CAUSE: .\{10,\}' orch/tasks/T572.md || { echo "no ROOT_CAUSE"; exit 1; }
grep -q '^FIX: .\{10,\}' orch/tasks/T572.md || { echo "no FIX"; exit 1; }
adb shell svc wifi enable >/dev/null 2>&1 || true; adb shell svc data enable >/dev/null 2>&1 || true
(cd android && ./gradlew -q :app:assembleDebug >/dev/null 2>&1) || { echo "build fail"; exit 1; }
echo PASS
