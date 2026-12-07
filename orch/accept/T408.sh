#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
export ANDROID_HOME="${ANDROID_HOME:-$HOME/development/android}"
O=$(cd android && timeout 40m ./gradlew -q :app:assemblePlayDebug :app:assembleGamesDebug :app:testPlayDebugUnitTest :app:testGamesDebugUnitTest 2>&1) || { tail -30 <<<"$O"; echo "gradle failed"; exit 1; }
A=$(find "$ANDROID_HOME/build-tools" -name aapt2 -type f | sort -V | tail -1)
G=$(find android/app/build/outputs/apk/games/debug -name '*.apk' | head -1); P=$(find android/app/build/outputs/apk/play/debug -name '*.apk' | head -1)
[ -s "$G" ] && [ -s "$P" ] || { echo "apks missing"; exit 1; }
BG=$($A dump badging "$G"); BP=$($A dump badging "$P")
grep -q <<<"$BG" "targetSdkVersion:'28'" || { echo "games not targetSdk 28"; exit 1; }
grep -q <<<"$BG" "package: name='org.lodos.app.games'" || { echo "games appId"; exit 1; }
grep -q <<<"$BP" "targetSdkVersion:'35'" || { echo "play not 35"; exit 1; }
S=$(grep -rln 'apk/debug/app-debug.apk' scripts orch/accept 2>/dev/null | grep -v '^orch/accept/T408.sh$' || true); [ -z "$S" ] || { echo "stale apk paths: $S"; exit 1; }
echo PASS
