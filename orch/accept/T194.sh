#!/bin/bash
set -e; set -o pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS
D=docs/research/S4-wine-prebuilt.md
[ -f $D ] || { echo "no doc"; exit 1; }
for s in '## candidates' '## recipe' '## verdict' '## searched'; do grep -q "^$s" $D || { echo "missing $s"; exit 1; }; done
R=$(grep -oE 'github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+' $D | sed 's#github.com/##; s/\.git$//; s/[.)]*$//' | sort -u)
n=0; for r in $R; do gh api "repos/$r" --jq .full_name >/dev/null 2>&1 && n=$((n+1)); done
echo "verified repos=$n"
[ $n -ge 3 ] || { echo "need >=3 real GitHub repos"; exit 1; }
grep -qiE 'licen[cs]e' $D || { echo "no license info"; exit 1; }
echo PASS
