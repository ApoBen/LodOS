#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
M=android/app/src/main
D=$M/java/org/lodos/app/DisplayActivity.kt
H=$(grep -rl 'object InstallOverlayMode\|class InstallOverlayMode' $M/java) || { echo "no InstallOverlayMode"; exit 1; }
grep -q 'first_install_done' <(cat $M/java/org/lodos/app/*.kt $M/java/org/lodos/app/*/*.kt) || { echo "no first_install_done pref"; exit 1; }
grep -q 'InstallOverlayMode' $D || { echo "DisplayActivity does not use InstallOverlayMode"; exit 1; }
grep -q 'startup_overlay_title' $D || { echo "startup title not used"; exit 1; }
grep -q 'name="startup_overlay_title">LodOS başlatılıyor<' $M/res/values-tr/strings.xml || { echo "tr string missing"; exit 1; }
grep -q 'name="startup_overlay_title"' $M/res/values/strings.xml || { echo "default string missing"; exit 1; }
grep -qE 'presentedFrames\(\)' <(sed -n '/installPoll\|frameCheck\|hideInstallOverlay/,+30p' $D) || { echo "overlay not hidden on presented frame"; exit 1; }
T=$(grep -rl 'InstallOverlayModeTest' android/app/src/test) || { echo "no test"; exit 1; }
grep -q 'InstallOverlayMode\.' $T || { echo "test does not call InstallOverlayMode"; exit 1; }
grep -q productFlavors android/app/build.gradle* && { echo "productFlavors re-added (D50)"; exit 1; }
O=$(cd android && timeout 40m ./gradlew -q :app:testDebugUnitTest --tests '*InstallOverlayMode*' :app:assembleDebug 2>&1) || { tail -30 <<<"$O"; echo "gradle failed"; exit 1; }
echo PASS
