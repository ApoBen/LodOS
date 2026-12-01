#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
[ -f scripts/phone-artcraft.sh ] || { echo "no script"; exit 1; }
O=$(timeout 40m bash scripts/phone-artcraft.sh 2>&1) || { tail -60 <<<"$O"; echo "rc!=0"; exit 1; }
tail -20 <<<"$O"
for k in REPO_ADDED=1 APP_WINDOW=1 CRASH=0; do grep -q "^$k" <<<"$O" || { echo "missing $k"; exit 1; }; done
grep -qE '^INSTALLED=.*craft' <<<"$O" || { echo "no craft pkg installed"; exit 1; }
grep -qE '^RENDERER=.+' <<<"$O" || { echo "no RENDERER line"; exit 1; }
P=docs/screens/T288-artcraft.png; [ -f $P ] && [ $(( $(date +%s) - $(stat -c %Y $P) )) -lt 3600 ] || { echo "png missing/stale"; exit 1; }
D=docs/research/artcraft-phone.md; grep -qE '^VERDICT: (works|partial|fails)' $D || { echo "no VERDICT"; exit 1; }
echo PASS
