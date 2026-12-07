#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
SO=android/app/src/main/jniLibs/arm64-v8a/liblodos_wl.so
NM=$(ls "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*/bin/llvm-nm 2>/dev/null | head -1); [ -n "$NM" ] || NM=llvm-nm
S=$("$NM" -D --defined-only "$SO")
grep -q 'Java_org_lodos_app_DisplayActivity_presentedFrames' <<<"$S" || { echo "symbol missing in staged .so"; exit 1; }
N=$(ls -t native/lodos-wl/src/*.rs | head -1); [ "$SO" -nt "$N" ] || { echo ".so older than $N"; exit 1; }
grep -q 'UnsatisfiedLinkError' android/app/src/main/java/org/lodos/app/DisplayActivity.kt && { echo "do not silence missing JNI (user)"; exit 1; }
grep -q 'build-rs.sh native/lodos-wl' scripts/stage-jnilibs.sh || { echo "stage-jnilibs does not build lodos-wl"; exit 1; }
grep -rq 'stage-jnilibs' android/app/build.gradle* || { echo "no staleness check in gradle"; exit 1; }
grep -q productFlavors android/app/build.gradle* && { echo "productFlavors (D50)"; exit 1; }
O=$(cd android && timeout 40m ./gradlew -q :app:assembleDebug 2>&1) || { tail -30 <<<"$O"; echo "gradle failed"; exit 1; }
unzip -l android/app/build/outputs/apk/debug/app-debug.apk | grep -q 'lib/arm64-v8a/liblodos_wl.so' || { echo "not in apk"; exit 1; }
echo PASS
