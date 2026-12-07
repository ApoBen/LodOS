#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -rq 'GameInviteOverlay' android/app/src/main || { echo "GameNative GameInviteOverlay not wired"; exit 1; }
O=$(timeout 30m bash scripts/phone-steam-overlay-test.sh 2>&1) || { tail -30 <<<"$O"; echo "overlay test failed"; exit 1; }
grep -E '^(OVERLAY_|FRIENDS_|ACH_)' <<<"$O"
for k in OVERLAY_SHOWN ACH_SHOWN OVERLAY_CLOSED; do grep -q "^$k=1$" <<<"$O" || { echo "$k missing"; exit 1; }; done
grep -qP '^FRIENDS_LISTED=\d+$' <<<"$O" || { echo "friends count missing"; exit 1; }
(cd android && ./gradlew -q :app:testDebugUnitTest) || { echo "unit tests failed"; exit 1; }
echo PASS
