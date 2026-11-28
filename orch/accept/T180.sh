#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
D=docs/research/mali-ahb-import.md; test -s $D
grep -q '^## A' $D && grep -q '^## B' $D
[ "$(grep -ciE 'verdict' $D)" -ge 2 ] || { echo "need 2 verdicts"; exit 1; }
grep -qE 'mesa-clc|precomp|mesa_clc' $D || { echo "no CLC build flags"; exit 1; }
[ "$(grep -cE 'github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+' $D)" -ge 3 ] || { echo "need >=3 repo refs"; exit 1; }
[ "$(wc -l <$D)" -ge 30 ] || { echo "too short"; exit 1; }
echo PASS
