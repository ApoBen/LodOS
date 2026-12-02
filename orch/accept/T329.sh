#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
for f in scripts/pc-phosh-session.sh scripts/pc-guest-init.sh; do
  for k in 'GSK_RENDERER=\$\{LODOS_GSK_RENDERER:-cairo\}' 'GTK_A11Y=none' 'NO_AT_BRIDGE=1' 'GIO_USE_VFS=local'; do
    grep -qE "export .*$k" $f || { echo "$f lacks $k"; exit 1; }; done; done
grep -q '^## Applied (T329)' docs/research/app-startup-pc.md || { echo "no Applied section"; exit 1; }
O=$(timeout 60m bash scripts/pc-app-matrix.sh 2>&1) || { tail -40 <<<"$O"; echo "matrix rc!=0"; exit 1; }
grep -E '^APP=' <<<"$O"
n=$(grep -cP '^APP=\S+ STATUS=OK COLD_MS=[0-9]+' <<<"$O"); [ "$n" -ge 3 ] || { echo "need >=3 OK apps, got $n"; exit 1; }
# baseline T321: cold 907-1079ms; cairo A/B gave ~411ms -> require every OK app cold < 700
bad=$(grep -oP '^APP=\S+ STATUS=OK COLD_MS=\K[0-9]+' <<<"$O" | awk '$1>=700' | wc -l)
[ "$bad" -eq 0 ] || { echo "$bad OK apps still cold>=700ms"; exit 1; }
echo PASS
