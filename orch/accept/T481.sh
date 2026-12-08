#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -rq submitGameFeedback android/app/src/main android/winlator/src/main
O=$(timeout 20m bash scripts/phone-feedback-test.sh 2>&1) || { tail -20 <<<"$O"; exit 1; }
grep -q "^FEEDBACK_FORM=1$" <<<"$O" && grep -q "^FEEDBACK_PAYLOAD_OK=1$" <<<"$O"
(cd android && ./gradlew -q :app:testDebugUnitTest)
echo PASS
