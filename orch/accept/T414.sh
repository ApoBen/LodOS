#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=docs/research/linux-game-launcher.md
[ -s $f ] || { echo "no doc"; exit 1; }
for k in VERDICT RUNNER IMPORT SEARCHED; do grep -qE "^$k=.{3,}" $f || { echo "missing $k"; exit 1; }; done
for n in Lutris Bottles Heroic; do grep -qi "$n" $f || { echo "missing $n"; exit 1; }; done
[ "$(grep -cE 'github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+' $f)" -ge 3 ] || { echo "need >=3 repo links"; exit 1; }
grep -qiE 'arm64|aarch64' $f || { echo "no arch info"; exit 1; }
echo PASS
