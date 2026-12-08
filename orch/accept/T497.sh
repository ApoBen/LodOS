#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
(cd android && ./gradlew -q :app:testDebugUnitTest)
ls android/app/src/test/java/org/lodos/app/launcher/ | grep -qi "GameLibrary"
echo PASS
