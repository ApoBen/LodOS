#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
J=android/app/src
[ -f $J/main/java/org/lodos/app/game/GameLaunchRequest.kt ] || { echo FAIL req; exit 1; }
grep -q 'createGame' $J/main/java/org/lodos/app/session/DesktopLaunchPlan.kt || { echo FAIL createGame; exit 1; }
grep -rq 'lodos-game.target' $J/main/java || { echo FAIL target; exit 1; }
ls $J/test/java/org/lodos/app/game/GameLaunchRequestTest.kt $J/test/java/org/lodos/app/session/GameSessionPlanTest.kt >/dev/null || { echo FAIL tests missing; exit 1; }
grep -qE 'lodos-ph[o]sh' $J/test/java/org/lodos/app/session/GameSessionPlanTest.kt || { echo "FAIL no-desktop-target assert missing"; exit 1; }
git diff HEAD -- android/app/build.gradle* | grep -qE '^\+.*(implementation|signingConfig)' && { echo "FAIL build.gradle dep/signing change"; exit 1; }
cd android && timeout 40m ./gradlew -q testDebugUnitTest --tests 'org.lodos.app.game.GameLaunchRequestTest' --tests 'org.lodos.app.session.GameSessionPlanTest'
echo PASS
