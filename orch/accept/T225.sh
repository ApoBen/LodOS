#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
C=CHANGELOG.md; R=docs/RELEASE.md; [ -f $C ] && [ -f $R ] || exit 1
grep -q '^## \[Unreleased\]' $C || { echo heading; exit 1; }
b=$(grep -cE '^\s*[-*] ' $C); [ $b -ge 60 ] || { echo "bullets $b"; exit 1; }
d=$(grep -E '^\s*[-*] ' $C | sort | uniq -d | wc -l); [ $d = 0 ] || { echo "dupes $d"; exit 1; }
[ $(grep -oE 'T[0-9]{3}' $C | sort -u | wc -l) -ge 30 ] || { echo "few task refs"; exit 1; }
for k in selftest license-audit SPDX BUILDING.md; do grep -q "$k" $R || { echo "release lacks $k"; exit 1; }; done
bad=0; for p in $(grep -oE 'scripts/[A-Za-z0-9_./-]+' $R | sed 's/[.,)]*$//' | sort -u); do [ -e "$p" ] || { echo "missing $p"; bad=1; }; done; [ $bad = 0 ]
grep -q CHANGELOG.md README.md && grep -q RELEASE.md README.md || { echo links; exit 1; }
echo PASS
