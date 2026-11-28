#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
F=$(find android/app/src/main -name BundledDriverInstaller.kt | head -1); test -n "$F" || { echo "no BundledDriverInstaller.kt"; exit 1; }
N=$(grep -rl 'BundledDriverInstaller' --include=*.kt android/app/src/main | grep -vc "BundledDriverInstaller.kt" || true)
[ "$N" -ge 1 ] || { echo "installer not called from app code"; exit 1; }
grep -q 'lodos.panvkDir' android/app/build.gradle* || { echo "no lodos.panvkDir property"; exit 1; }
cd android
O=$(./gradlew -q :app:testDebugUnitTest --tests '*BundledDriverInstallerTest' --tests '*DriverImportTest' --tests '*GuestGpuEnvTest' 2>&1) || { tail -30 <<<"$O"; echo "tests failed"; exit 1; }
R=app/build/test-results/testDebugUnitTest
T=$(grep -ho 'tests="[0-9]*"' $R/TEST-*BundledDriverInstallerTest.xml | grep -o '[0-9]*')
[ "${T:-0}" -ge 5 ] || { echo "BundledDriverInstallerTest tests=$T <5"; exit 1; }
grep -q 'failures="0"' $R/TEST-*BundledDriverInstallerTest.xml
O=$(./gradlew -q :app:assembleDebug 2>&1) || { tail -20 <<<"$O"; echo "default build failed"; exit 1; }
APK=$(ls -t app/build/outputs/apk/debug/*.apk | head -1)
! unzip -l "$APK" | grep -q 'assets/panvk/' || { echo "default APK contains panvk assets"; exit 1; }
if [ -s ../build/panvk-jim-glibc/libvulkan_panfrost.so ]; then
  O=$(./gradlew -q :app:assembleDebug -Plodos.panvkDir=/mnt/SSD/LodOS/build/panvk-jim-glibc 2>&1) || { tail -20 <<<"$O"; echo "opt-in build failed"; exit 1; }
  unzip -l "$APK" | grep -q 'assets/panvk/libvulkan_panfrost.so' || { echo "opt-in APK lacks driver"; exit 1; }
  ./gradlew -q :app:assembleDebug >/dev/null 2>&1   # restore default APK
fi
echo "BundledDriverInstallerTest tests=$T"
echo PASS
