#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: COLORTEST_OK=1 GAME_RED_OK=1 SHOTS=1' orch/tasks/T652.md || { echo "no RESULT"; exit 1; }
for f in docs/screens/T652-hades-menu.png docs/screens/T652-hades-ingame.png; do [ -s "$f" ] || { echo "missing $f"; exit 1; }; done
[ docs/site/img/game.webp -nt docs/screens/T618-mangohud.png ] || { echo "site image not replaced"; exit 1; }
O=$(timeout 15m bash scripts/phone-colortest.sh 2>&1); grep -q 'COLORS_OK=1' <<<"$O" || { tail -5 <<<"$O"; exit 1; }
echo PASS
