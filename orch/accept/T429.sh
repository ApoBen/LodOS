#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
A=android/app/src/main/java/org/lodos/app/DisplayActivity.kt
grep -qE 'external fun presentedFrames\(\): Long' $A || { echo "no external presentedFrames"; exit 1; }
grep -qE 'FrameCountSource \{ *-1L *\}' $A && { echo "stub still there"; exit 1; }
grep -qE 'FrameCountSource.*presentedFrames\(\)|presentedFrames\(\)' <(grep -v 'external fun' $A) || { echo "presentedFrames not called"; exit 1; }
grep -q 'Java_org_lodos_app_DisplayActivity_presentedFrames' native/lodos-wl/src/lib.rs || { echo "jni symbol gone"; exit 1; }
grep -q -- '--ez hud true' scripts/phone-wine.sh || { echo "phone-wine.sh no hud extra"; exit 1; }
grep -q 'LODOS_HUD' scripts/hades.sh || { echo "hades.sh no LODOS_HUD"; exit 1; }
bash -n scripts/phone-wine.sh && bash -n scripts/hades.sh
grep -qE '/mnt/SSD/games|Hades[^ ]*GOG' scripts/hades.sh scripts/phone-wine.sh && { echo "literal user path (R99)"; exit 1; }
grep -q productFlavors android/app/build.gradle* && { echo "productFlavors re-added (D50)"; exit 1; }
O=$(cd android && timeout 40m ./gradlew -q :app:testDebugUnitTest --tests '*hud*' :app:assembleDebug 2>&1) || { tail -30 <<<"$O"; echo "gradle failed"; exit 1; }
echo PASS
