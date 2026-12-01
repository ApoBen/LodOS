#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
F=android/app/src/main/java/org/lodos/app/DisplayActivity.kt
grep -q 'SCREEN_ORIENTATION_LOCKED' $F || { echo "no orientation lock in DisplayActivity"; exit 1; }
git diff --quiet HEAD -- android/app/build.gradle.kts || { echo "build.gradle.kts changed (signing must not change)"; exit 1; }
cd android && ./gradlew -q :app:testDebugUnitTest :app:assembleDebug 2>&1 | tail -20
echo PASS
