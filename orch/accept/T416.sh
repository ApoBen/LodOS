#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
export ANDROID_HOME="${ANDROID_HOME:-$HOME/development/android}"
! grep -q 'productFlavors' android/app/build.gradle.kts || { echo "flavors still there"; exit 1; }
! grep -rlE 'apk/(play|games)/|org\.lodos\.app\.games' scripts orch/accept/T409.sh orch/accept/T410.sh 2>/dev/null | grep -q . || { echo "stale refs: $(grep -rlE 'apk/(play|games)/|org\.lodos\.app\.games' scripts | head -3)"; exit 1; }
O=$(cd android && timeout 40m ./gradlew -q :app:assembleDebug :app:testDebugUnitTest 2>&1) || { tail -30 <<<"$O"; echo "gradle failed"; exit 1; }
A=$(find "$ANDROID_HOME/build-tools" -name aapt2 -type f | sort -V | tail -1); P=android/app/build/outputs/apk/debug/app-debug.apk
B=$($A dump badging $P); grep -q "package: name='org.lodos.app'" <<<"$B" || { echo "appId"; exit 1; }
grep -q "targetSdkVersion:'28'" <<<"$B" || { echo "not targetSdk 28"; exit 1; }
echo PASS
