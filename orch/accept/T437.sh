#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -qE '^REPO=.+' docs/research/T437-tablet.md || { echo "no reuse research"; exit 1; }
grep -rqE 'zwp_tablet|tablet_manager|TabletManager' native/lodos-wl/src || { echo "no tablet-v2 in lodos-wl"; exit 1; }
grep -rqE 'TOOL_TYPE_STYLUS' android/app/src/main/java || { echo "no stylus handling"; exit 1; }
O=$(cd native/lodos-wl && timeout 30m cargo test tablet 2>&1) || { tail -30 <<<"$O"; echo "cargo test failed"; exit 1; }
grep -qE 'test result: ok\. [1-9][0-9]* passed' <<<"$O" || { echo "no tablet tests ran"; exit 1; }
grep -q productFlavors android/app/build.gradle* && { echo "productFlavors (D50)"; exit 1; }
O=$(cd android && timeout 40m ./gradlew -q :app:testDebugUnitTest --tests '*tylus*' :app:assembleDebug 2>&1) || { tail -30 <<<"$O"; echo "gradle failed"; exit 1; }
echo PASS
