#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
grep -q 'CHOSEN=' docs/research/linux-game-mode.md || { echo "no reuse decision"; exit 1; }
S=$(sed -n '/^## Game mode app T413/,/^## [^G]/p' docs/research/linux-game-mode.md)
grep -q 'GAMEMODE_APP=1' <<<"$S" && grep -q 'LAUNCHED_FROM_APP=1' <<<"$S" || { echo "not proven"; exit 1; }
for p in docs/screens/T413-gamemode.png docs/screens/T413-hades.png; do [ -s $p ] || { echo "no $p"; exit 1; }; done
echo PASS
