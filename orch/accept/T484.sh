#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 60m bash scripts/phone-steam-props-test.sh 2>&1) || { tail -30 <<<"$O"; exit 1; }
for k in LAUNCH_CHOICE_REMEMBERED LAUNCH_ARGS_APPLIED FILE_LOCATION_OK FAVORITE_SYNC VERIFY_OK DLC_LIST CLOUD_TOGGLE WORKSHOP_LIST; do grep -q "^$k=1$" <<<"$O" || { echo "$k missing"; exit 1; }; done
(cd android && ./gradlew -q :app:testDebugUnitTest)
[ -s docs/screens/T484-props.png ]
echo PASS
