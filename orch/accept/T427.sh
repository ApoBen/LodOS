#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
D=android/app/src/main/java/org/lodos/app/hud
for c in SystemMetrics FrameStats PerformanceHudView; do grep -rqE "class $c\b|object $c\b" $D || { echo "missing $c"; exit 1; }; done
grep -q 'PerformanceHudView' android/app/src/main/java/org/lodos/app/DisplayActivity.kt || { echo "HUD not wired in DisplayActivity"; exit 1; }
T=$(grep -rlE 'SystemMetrics|FrameStats' android/app/src/test || true)
[ -n "$T" ] || { echo "no hud tests"; exit 1; }
grep -q '/proc/stat\|proc_stat\|procStat' $T || { echo "tests do not cover /proc/stat"; exit 1; }
grep -q productFlavors android/app/build.gradle* && { echo "productFlavors re-added (D50)"; exit 1; }
O=$(cd android && timeout 40m ./gradlew -q :app:testDebugUnitTest --tests '*hud*' :app:assembleDebug 2>&1) || { tail -30 <<<"$O"; echo "gradle failed"; exit 1; }
echo PASS
