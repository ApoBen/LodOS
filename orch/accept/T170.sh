#!/bin/bash
set -e
cd /mnt/SSD/LodOS
S=$(awk '/## perf diag \(T170\)/,0' docs/research/turnip-tablet.md)
[ -n "$S" ] || { echo "no T170 section"; exit 1; }
n=$(grep -cE '\| *[0-9]{2,5} *\|' <<<"$S" || true)
[ "$n" -ge 3 ] || { echo "need >=3 measured variants in table (got $n)"; exit 1; }
grep -qiE 'conclusion' <<<"$S" || { echo "no conclusion"; exit 1; }
echo PASS
