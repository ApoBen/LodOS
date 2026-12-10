#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 30m bash scripts/phone-shortcut-test.sh 2>&1) || { tail -20 <<<"$O"; exit 1; }
grep -q "^DESKTOP_ENTRY=1$" <<<"$O" && grep -q "^ANDROID_PIN=1$" <<<"$O" && grep -q "^PIN_LAUNCH_OK=1$" <<<"$O" && grep -q "^NATIVE_LOOK=1$" <<<"$O"
(cd android && ./gradlew -q :app:testDebugUnitTest)
echo PASS
