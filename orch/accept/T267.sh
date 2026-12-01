#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
T=$(ls -t docs/parity/phone-*.tsv 2>/dev/null | head -1)
[ -n "$T" ] || { echo "no phone tsv"; exit 1; }
for m in cpu1 cpuN fs spawn; do
  awk -F'\t' -v m=$m '$1==m && $4~/^[0-9]+\.[0-9][0-9]$/ && $4>0 && $4<=3{f=1} END{exit !f}' $T || { echo "bad/missing $m in $T"; exit 1; }
done
P=docs/PARITY.md
[ -f $P ] || { echo "no $P"; exit 1; }
grep -q "$(basename $T)" $P || { echo "PARITY.md does not link $T"; exit 1; }
grep -qi 'glmark2\|glesprobe' $P && grep -qi 'root' $P || { echo "PARITY.md missing GPU or hard-limits section"; exit 1; }
echo PASS
