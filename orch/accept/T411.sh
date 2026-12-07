#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -q '^## Gamepad' docs/research/gamenative-reuse.md || { echo "no gamepad doc"; exit 1; }
O=$(cd android && timeout 40m ./gradlew -q :app:assembleGamesDebug :app:testGamesDebugUnitTest 2>&1) || { tail -30 <<<"$O"; echo "gradle failed"; exit 1; }
grep -rlq -i 'gamepad\|xinput' android/app/src/test || { echo "no gamepad tests"; exit 1; }
echo PASS
