#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
D=docs/research/game-mode.md; [ -f $D ] || { echo "no doc"; exit 1; }
for s in '## Reuse' '## Present path' '## LAUNCH backend' '## Risks' '## Tasks'; do grep -q "^$s" $D || { echo "missing: $s"; exit 1; }; done
grep -q 'org.lodos.app.game.LAUNCH' $D || { echo "contract not addressed"; exit 1; }
grep -qi 'gamescope' $D && grep -qi 'winlator' $D && grep -qi 'license\|lisans' $D || { echo "reuse incomplete"; exit 1; }
[ $(grep -cE '^[0-9]+\.' <(sed -n '/^## Tasks/,$p' $D)) -ge 3 ] || { echo "need >=3 numbered tasks"; exit 1; }
echo PASS
