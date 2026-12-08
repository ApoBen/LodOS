#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 20m bash scripts/phone-back-guard-test.sh 2>&1) || { tail -20 <<<"$O"; exit 1; }
grep -q "^BACK_KEEPS_GAME=1$" <<<"$O" && grep -q "^EXIT_CONFIRMED=1$" <<<"$O"
(cd android && ./gradlew -q :app:testDebugUnitTest)
echo PASS
