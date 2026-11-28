#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
grep -q 'manifest' android/app/src/main/java/org/lodos/app/device/BundledDriverInstaller.kt || { echo "no manifest path"; exit 1; }
cd android
O=$(./gradlew -q :app:testDebugUnitTest --tests '*BundledDriverInstallerTest' 2>&1) || { tail -30 <<<"$O"; echo "tests failed"; exit 1; }
X=$(ls app/build/test-results/testDebugUnitTest/TEST-*BundledDriverInstallerTest.xml)
T=$(grep -ho 'tests="[0-9]*"' $X | head -1 | grep -o '[0-9]*'); echo "tests=$T"
[ "${T:-0}" -ge 12 ] || { echo "need >=12 tests (9 old + 3 new)"; exit 1; }
grep -q 'failures="0"' $X && grep -q 'errors="0"' $X
O=$(./gradlew -q :app:assembleDebug 2>&1) || { tail -20 <<<"$O"; echo "default build failed"; exit 1; }
APK=$(ls -t app/build/outputs/apk/debug/*.apk | head -1)
! unzip -l "$APK" | grep -q 'assets/panvk/' || { echo "default APK has panvk assets"; exit 1; }
if [ -s ../build/panvk-jim-glibc/libvulkan_panfrost.so ]; then
  O=$(./gradlew -q :app:assembleDebug -Plodos.panvkDir=/mnt/SSD/LodOS/build/panvk-jim-glibc 2>&1) || { tail -20 <<<"$O"; echo "opt-in build failed"; exit 1; }
  M=$(unzip -p "$APK" assets/panvk/manifest.txt) || { echo "no manifest in opt-in APK"; ./gradlew -q :app:assembleDebug >/dev/null 2>&1; exit 1; }
  echo "$M"
  S=$(sha256sum ../build/panvk-jim-glibc/libvulkan_panfrost.so | cut -d' ' -f1)
  ./gradlew -q :app:assembleDebug >/dev/null 2>&1
  grep -q "$S" <<<"$M" || { echo "manifest sha mismatch"; exit 1; }
fi
echo PASS
