#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
! grep -n "SNAPSHOT" android/winlator/build.gradle.kts | grep -v "^#"
(cd android && ./gradlew -q :app:compileDebugKotlin)
echo PASS
