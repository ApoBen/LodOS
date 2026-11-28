#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
S=android/app/src/main/java/org/lodos/app
test -f $S/session/ImeBinds.kt
! grep -q '^import android' $S/session/ImeBinds.kt || { echo "ImeBinds must be pure"; exit 1; }
grep -q 'liblodos_ime.so' android/app/build.gradle.kts
grep -q 'liblodos_ime.so' scripts/stage-jnilibs.sh
grep -q 'imeBinds' $S/session/GuestSessionService.kt
grep -qi 'APK staging' docs/design/ime-bridge.md
cd android
timeout 25m ./gradlew -q :app:testDebugUnitTest --tests '*ImeBinds*' :app:assembleDebug >/tmp/T159.log 2>&1 || { tail -40 /tmp/T159.log; exit 1; }
cd ..
R=android/app/build/test-results/testDebugUnitTest
x=$(ls $R/TEST-*ImeBindsTest*.xml | head -1)
grep -q 'failures="0"' "$x" && grep -q 'errors="0"' "$x" || { echo "ImeBindsTest failed"; exit 1; }
n=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9); echo "tests=$n"; [ "$n" -ge 4 ]
APK=$(ls android/app/build/outputs/apk/debug/*.apk | head -1)
unzip -l "$APK" | grep -q 'lib/arm64-v8a/liblodos_ime.so' || { echo "lib missing in apk"; exit 1; }
T=$(mktemp -d); unzip -q -o "$APK" lib/arm64-v8a/liblodos_ime.so -d "$T"
F=$(file "$T/lib/arm64-v8a/liblodos_ime.so"); echo "$F"; rm -rf "$T"
grep -q 'ARM aarch64' <<<"$F" && grep -q 'statically linked' <<<"$F" || { echo "not static aarch64"; exit 1; }
echo PASS
