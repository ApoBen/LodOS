#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*RootfsManifestParseTest*' --tests '*HttpRootfsRepoTest*' --tests '*RootfsVariantTest*' :app:assembleDebug >/tmp/T108.log 2>&1 || { tail -40 /tmp/T108.log; exit 1; }
cd ..
x=$(ls android/app/build/test-results/testDebugUnitTest/TEST-*RootfsManifestParseTest*.xml | head -1)
n=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' "$x" | head -1 | tr -dc 0-9); e=$(grep -o 'errors="[0-9]*"' "$x" | head -1 | tr -dc 0-9)
echo "tests=$n failures=$f errors=$e"; [ "$n" -ge 5 ] && [ "$f" = 0 ] && [ "$e" = 0 ]
grep -q 'fun parseSpec' android/app/src/main/java/org/lodos/app/setup/HttpRootfsRepo.kt
grep -q 'example.invalid' android/app/src/main/java/org/lodos/app/setup/HttpRootfsRepo.kt
git diff --quiet HEAD -- android/app/src/main/assets/rootfs-manifest.json
echo PASS
