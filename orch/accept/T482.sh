#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 30m bash scripts/phone-touchmode-test.sh 2>&1) || { tail -20 <<<"$O"; exit 1; }
for k in TRACKPAD_RELATIVE SENS_SCALES DIRECT_ABS TAP_CLICK; do grep -q "^$k=1$" <<<"$O" || { echo "$k missing"; exit 1; }; done
(cd android && ./gradlew -q :app:testDebugUnitTest)
echo PASS
