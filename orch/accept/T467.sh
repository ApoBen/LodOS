#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -rq 'UserLoginScreen' android/app/src/main android/winlator/src/main || { echo "GameNative login screen not used"; exit 1; }
! grep -q 'main_btn_steam' android/app/src/main/res/layout/activity_main.xml || { echo "MainActivity steam button still there"; exit 1; }
O=$(timeout 30m bash scripts/phone-steam-ui-test.sh 2>&1) || { tail -30 <<<"$O"; echo "ui test failed"; exit 1; }
grep -E '^(STEAM_|GC_|LOGIN_)' <<<"$O"
n=$(grep -oP '^STEAM_OWNED_LISTED=\K[0-9]+' <<<"$O"); [ -n "$n" ] && [ "$n" -ge 1 ] || { echo "owned list empty"; exit 1; }
grep -q '^LOGIN_FRONT=1$' <<<"$O" || { echo "login not in front"; exit 1; }
for f in T467-library T467-login; do [ -s docs/screens/$f.png ] || { echo "no $f.png"; exit 1; }; done
(cd android && ./gradlew -q :app:testDebugUnitTest) || { echo "unit tests failed"; exit 1; }
echo PASS
