#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -q 'gnome-control-center' android/app/src/main/java/org/lodos/app/DesktopPackages.kt || { echo "pkg missing"; exit 1; }
grep -rq 'gnome-control-center' android/app/src/test || { echo "no test"; exit 1; }
(cd android && timeout 30m ./gradlew -q :app:testDebugUnitTest) || { echo "unit tests fail"; exit 1; }
echo PASS
