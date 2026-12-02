#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
for f in lodos-game-run lodos-game.target lodos-game.service; do [ -f scripts/guest/$f ] || { echo "FAIL $f"; exit 1; }; done
grep -q 'lodos-game-run' scripts/guest/lodos-game.service || { echo FAIL svc; exit 1; }
grep -rlq 'lodos-game-run' scripts --include='*setup*' || grep -rq 'lodos-game-run' scripts/*setup* || { echo "FAIL not installed by setup"; exit 1; }
grep -qE 'pkill|killall|systemctl' scripts/test-game-run.sh scripts/guest/lodos-game-run && { echo "FAIL forbidden kill/systemctl"; exit 1; }
out=$(timeout 120 bash scripts/test-game-run.sh 2>&1) || { tail -20 <<<"$out"; echo FAIL test; exit 1; }
for k in GAME_RUN_TRUE=0 GAME_RUN_FALSE=1 GAME_RUN_ARGS=ok; do grep -q "^$k" <<<"$out" || { tail -20 <<<"$out"; echo "FAIL $k"; exit 1; }; done
echo PASS
