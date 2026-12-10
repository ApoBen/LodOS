#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -q '^INSTALL_PATH: /.\{5,\}' orch/tasks/T597.md || { echo "no INSTALL_PATH"; exit 1; }
grep -q '^RESULT: .\{10,\}' orch/tasks/T597.md || { echo "no RESULT"; exit 1; }
P=$(grep -m1 '^INSTALL_PATH: ' orch/tasks/T597.md | cut -c15-)
[ "$(adb shell run-as org.lodos.app sh -c "ls '$P' 2>/dev/null | wc -l" 2>/dev/null | tr -d '\r' || echo 0)" -gt 0 ] || [ "$(adb shell "ls '$P' 2>/dev/null | wc -l" | tr -d '\r')" -gt 0 ] || { echo "install path empty"; exit 1; }
(cd android && ./gradlew -q :app:assembleDebug >/dev/null 2>&1) || { echo "build fail"; exit 1; }
echo PASS
