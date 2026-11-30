#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
source orch/env.sh
[ -f scripts/phone-nav.sh ] || { echo "no script"; exit 1; }
O=$(timeout 30m bash scripts/phone-nav.sh 2>&1) || { tail -60 <<<"$O"; echo "rc!=0"; exit 1; }
tail -20 <<<"$O"
for k in CRASH=0 OSK_TOGGLE=1 TOP_PANEL=1 OVERVIEW=1 ACTIVITY_ALIVE=1 BACK_OVERVIEW=1 FILES_CLOSED=1; do grep -q "^$k" <<<"$O" || { echo "missing $k"; exit 1; }; done
grep -q 'BackPressed\|OnBackInvoked' android/app/src/main/java/org/lodos/app/DisplayActivity.kt || { echo "no gesture exclusion"; exit 1; }
P=docs/screens/T251-overview.png
[ -f $P ] && [ $(( $(date +%s) - $(stat -c %Y $P) )) -lt 3600 ] || { echo "png missing/stale"; exit 1; }
echo PASS
