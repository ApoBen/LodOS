#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
(cd android && ./gradlew -q :app:testDebugUnitTest)
grep -q "bad appid" android/app/src/main/java/org/lodos/app/launcher/SteamBridge.kt
echo PASS
