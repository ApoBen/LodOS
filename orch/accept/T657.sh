#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: MIC_CODE=1 MIC_TESTS=1 EMU_SETTING_OFF=1' orch/tasks/T657.md || { echo "no RESULT"; exit 1; }
(cd native/lodos-audio && timeout 15m cargo test -q 2>&1 | tail -5) | grep -q "test result: ok" || { echo "rust tests"; exit 1; }
cd android && timeout 30m ./gradlew -q :app:testDebugUnitTest >/tmp/T657.log 2>&1 || { tail -20 /tmp/T657.log; exit 1; }
echo PASS
