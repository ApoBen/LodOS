#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
[ ! -e android/winlator/src/main/java/stubs/app/gamenative/workshop/WorkshopManager.kt ] && ! find android/winlator -path '*stubs*' -name WorkshopManager.kt | grep -q . || { echo "stub still present"; exit 1; }
f=$(find android/winlator/src/main/java -name WorkshopManager.kt | head -1); [ -n "$f" ] && [ "$(wc -l < "$f")" -gt 1000 ] || { echo "real WorkshopManager missing"; exit 1; }
grep -q '^WIRED:' orch/tasks/T653.md || { echo "no WIRED line"; exit 1; }
cd android && timeout 40m ./gradlew -q :app:assembleDebug :app:testDebugUnitTest >/tmp/T653.gradle.log 2>&1 || { tail -30 /tmp/T653.gradle.log; exit 1; }
echo PASS
