#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cd android
timeout 20m ./gradlew -q :app:testDebugUnitTest --tests '*RootfsVariantTest*' --tests '*HttpRootfsRepoTest*' --tests '*RootfsSpaceTest*' :app:assembleDebug >/tmp/T102.log 2>&1 || { tail -40 /tmp/T102.log; exit 1; }
cd ..
x=$(ls android/app/build/test-results/testDebugUnitTest/TEST-*RootfsVariantTest*.xml | head -1)
n=$(grep -o 'tests="[0-9]*"' "$x" | head -1 | tr -dc 0-9); f=$(grep -o 'failures="[0-9]*"' "$x" | head -1 | tr -dc 0-9)
echo "tests=$n failures=$f"; [ "$n" -ge 4 ] && [ "$f" = 0 ]
grep -q 'fun selectManifestKey' android/app/src/main/java/org/lodos/app/setup/HttpRootfsRepo.kt
grep -q 'selectManifestKey(' <(sed -n '/fun rootfsSpec/,/^        }/p' android/app/src/main/java/org/lodos/app/setup/HttpRootfsRepo.kt)
git diff --quiet HEAD -- android/app/src/main/assets/rootfs-manifest.json
echo PASS
