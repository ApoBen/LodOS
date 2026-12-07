#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 25m bash scripts/phone-gamemode-test.sh 2>&1) || { tail -30 <<<"$O"; echo "script failed"; exit 1; }
tail -8 <<<"$O"
for k in MENU_SHOWN=1 LAUNCHER_SHOWN=1 GAME_STARTED=1 FRAME_NONBLACK=1; do grep -qx "$k" <<<"$O" || { echo "missing $k"; exit 1; }; done
for f in docs/screens/T445-menu.png docs/screens/T445-game.png; do [ -s "$f" ] || { echo "no $f"; exit 1; }; done
grep -q 'android:visibility="gone"' <(grep -A2 main_btn_game_launcher android/app/src/main/res/layout/activity_main.xml) && { echo "launcher button still hidden"; exit 1; }
echo PASS
