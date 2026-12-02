#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
[ -f scripts/pc-app-matrix.sh ] || { echo "no script"; exit 1; }
O=$(timeout 60m bash scripts/pc-app-matrix.sh 2>&1) || { tail -60 <<<"$O"; echo "rc!=0"; exit 1; }
tail -15 <<<"$O"
[ $(grep -cP '^APP=\S+ STATUS=(OK|CRASH|NO_WINDOW|MISSING) COLD_MS=\S+ WARM_MS=\S+' <<<"$O") -ge 5 ] || { echo "need >=5 apps in matrix"; exit 1; }
[ $(grep -cP '^APP=\S+ STATUS=OK COLD_MS=[0-9]+' <<<"$O") -ge 2 ] || { echo "need >=2 measured OK apps"; exit 1; }
grep -q '^TOP_CAUSE=.\{10,\}' <<<"$O" || { echo "no TOP_CAUSE"; exit 1; }
D=docs/research/app-startup-pc.md; [ -f $D ] || { echo "no doc"; exit 1; }
for s in '## Causes' '## Fix tasks'; do grep -q "^$s" $D || { echo "missing $s"; exit 1; }; done
[ $(sed -n '/^## Fix tasks/,$p' $D | grep -cE '^[0-9]+\.') -ge 2 ] || { echo "need >=2 fix tasks"; exit 1; }
echo PASS
