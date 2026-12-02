#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
L=android/app/src/main/java/org/lodos/app/launcher
ls $L/*.kt >/dev/null 2>&1 || { echo "no launcher package"; exit 1; }
[ -f android/app/src/test/java/org/lodos/app/launcher/GameLibraryTest.kt ] || { echo "no GameLibraryTest"; exit 1; }
grep -rq 'org.lodos.app.game.LAUNCH' $L || { echo "launch contract not used"; exit 1; }
grep -rqE 'Runtime\.getRuntime\(\)\.exec|ProcessBuilder' $L && { echo "launcher must not exec"; exit 1; }
grep -rq 'GameProfileStore' $L || { echo "does not reuse GameProfileStore"; exit 1; }
grep -q 'launcher\.' android/app/src/main/AndroidManifest.xml || { echo "activity not in manifest"; exit 1; }
for f in $L/*.kt; do head -1 "$f" | grep -q 'SPDX-License-Identifier: GPL-3.0-or-later' || { echo "missing SPDX: $f"; exit 1; }; done
git diff --quiet HEAD -- android/app/build.gradle.kts android/app/build.gradle 2>/dev/null || { git diff HEAD -- android/app/build.gradle* | grep -E '^\+.*implementation' && { echo "new dependency added"; exit 1; }; true; }
cd android && timeout 40m ./gradlew -q testDebugUnitTest --tests 'org.lodos.app.launcher.*' assembleDebug
echo PASS
