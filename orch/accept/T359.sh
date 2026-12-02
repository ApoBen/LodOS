#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
C=$(ls -d native/lodos-w?/ | grep -v ime | head -1)
grep -rqE 'setFrameRate' android/app/src/main/java || { echo "no setFrameRate"; exit 1; }
grep -rqE 'preferredDisplayModeId' android/app/src/main/java || { echo "no preferredDisplayModeId"; exit 1; }
grep -rqi 'choreographer' "$C/src" || { echo "no choreographer pacing"; exit 1; }
! grep -q 'refresh: 60_000' "$C/src/lib.rs" || { echo "refresh still hardcoded"; exit 1; }
O=$(cd "$C" && cargo test 2>&1) || { tail -30 <<<"$O"; echo "cargo test fail"; exit 1; }
grep -qE 'test result: ok' <<<"$O" || { echo "no cargo results"; exit 1; }
O=$(cd android && ./gradlew -q testDebugUnitTest 2>&1) || { tail -30 <<<"$O"; echo "gradle tests fail"; exit 1; }
ls android/app/build/test-results/testDebugUnitTest/*.xml | xargs grep -liE 'refresh|framerate|displaymode' >/dev/null || { echo "no refresh/mode JVM test"; exit 1; }
O=$(cd android && ./gradlew -q assembleDebug 2>&1) || { tail -20 <<<"$O"; echo "assemble fail"; exit 1; }
echo PASS
