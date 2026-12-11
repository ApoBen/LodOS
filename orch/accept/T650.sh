#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
t=android/app/src/test/java/org/lodos/app/game/MangoHudConfigTest.kt
[ "$(grep -c '@Test' $t)" -ge 3 ] || { echo "need >=3 tests"; exit 1; }
o="${TMPDIR:-/tmp}/T650.test"
(cd android && timeout 25m ./gradlew -q :app:testDebugUnitTest --tests 'org.lodos.app.game.MangoHudConfigTest' >"$o" 2>&1) || { tail -20 "$o"; exit 1; }
echo PASS
