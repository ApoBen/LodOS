#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
# resource: runs ./gradlew (gradle lane)
cd "$(git rev-parse --show-toplevel)"
source orch/local/env 2>/dev/null || true
[ -n "${TABLET_SERIAL:-}" ] || { echo "no TABLET_SERIAL"; exit 1; }
grep -nE 'minOf\(dm\.widthPixels, *dm\.heightPixels\)' android/app/src/main/java/org/lodos/app/session/GuestSessionService.kt && { echo "still forcing portrait"; exit 1; }
(cd android && ./gradlew -q :app:testDebugUnitTest) >/tmp/t281-jvm.log 2>&1 || { tail -30 /tmp/t281-jvm.log; echo "JVM tests failed"; exit 1; }
grep -rlE '2960x1848|2960, *1848' android/app/src/test >/dev/null || { echo "no landscape JVM test"; exit 1; }
L=$(bash scripts/tablet-app-showcase.sh 2>&1 | tail -200) || { echo "$L" | tail -30; echo "script rc!=0"; exit 1; }
echo "$L" | grep -E 'PHOC_INI_MODE|APP_GL_RENDERER|HOST_SCALE' || true
sz=$(adb -s "$TABLET_SERIAL" shell wm size | tr -d '\r' | sed -n 's/^Physical size: //p'); W=${sz%x*}; H=${sz#*x}
o=$(adb -s "$TABLET_SERIAL" shell dumpsys display | grep -m1 -oE 'mCurrentOrientation=[0-9]' | cut -d= -f2)
if [ "$o" = 1 ] || [ "$o" = 3 ]; then exp="$((W>H?W:H))x$((W>H?H:W))"; else exp="$((W<H?W:H))x$((W<H?H:W))"; fi
grep -qE "^PHOC_INI_MODE=$exp\$" <<<"$L" || { echo "mode != current orientation ($exp)"; exit 1; }
grep -qE '^APP_GL_RENDERER=.*(Turnip|Adreno)' <<<"$L" || { echo "renderer not Turnip"; exit 1; }
[ -s docs/screens/T281-tablet-landscape.png ] || { echo "no T281 PNG"; exit 1; }
echo PASS
