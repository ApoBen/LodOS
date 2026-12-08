#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 60m bash scripts/phone-stores-test.sh 2>&1) || { tail -30 <<<"$O"; exit 1; }
for k in GOG_TAB EPIC_TAB AMAZON_TAB; do grep -q "^$k=1$" <<<"$O" || { echo "$k missing"; exit 1; }; done
(cd android && ./gradlew -q :app:testDebugUnitTest)
echo PASS
