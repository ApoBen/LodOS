#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 30m bash scripts/phone-gamecenter-test.sh 2>&1) || { tail -30 <<<"$O"; echo "script failed"; exit 1; }
tail -8 <<<"$O"
for k in DESKTOP_DIRECT=1 GAMECENTER_WINDOW=1 LAUNCH_VIA_BRIDGE=1 SETTING_APPLIED=1 GAME_STARTED=1 FRAME_NONBLACK=1; do grep -qx "$k" <<<"$O" || { echo "missing $k"; exit 1; }; done
for f in docs/screens/T447-gamecenter.png docs/screens/T447-game.png; do [ -s "$f" ] || { echo "no $f"; exit 1; }; done
[ -d guest/gamecenter ] && ls tests/gamecenter/* >/dev/null 2>&1 || { echo "own app guest/gamecenter + tests/gamecenter required"; exit 1; }
python3 -m pytest -q tests/gamecenter >/dev/null 2>&1 || python3 -m unittest discover -s tests/gamecenter -q || { echo "gamecenter unit tests fail"; exit 1; }
grep -rqi 'heroic\|lutris' guest/gamecenter && { echo "must be own app, not heroic/lutris"; exit 1; }
grep -qi heroic scripts/guest-gamemode-setup.sh && { echo "guest-gamemode-setup.sh still installs Heroic"; exit 1; }
echo PASS
