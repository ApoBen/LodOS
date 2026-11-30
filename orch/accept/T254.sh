#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
[ -f scripts/phone-files.sh ] || { echo "no script"; exit 1; }
O=$(timeout 30m bash scripts/phone-files.sh 2>&1) || { tail -60 <<<"$O"; echo "rc!=0"; exit 1; }
tail -20 <<<"$O"
for k in CRASH=0 SDCARD_LINK=1 SCROLL=1 LONGPRESS_MENU=1; do grep -q "^$k" <<<"$O" || { echo "missing $k"; exit 1; }; done
n=$(grep -oP '^HOME_DIRS=\K[0-9]+' <<<"$O"); [ "${n:-0}" -ge 4 ] || { echo "home dirs $n"; exit 1; }
P=docs/screens/T254-files-home.png; [ -f $P ] && [ $(( $(date +%s) - $(stat -c %Y $P) )) -lt 3600 ] || { echo "png missing/stale"; exit 1; }
echo PASS
