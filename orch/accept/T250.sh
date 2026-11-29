#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
source orch/env.sh
[ -f scripts/phone-size.sh ] || { echo "no script"; exit 1; }
O=$(timeout 40m bash scripts/phone-size.sh 2>&1) || { tail -60 <<<"$O"; echo "rc!=0"; exit 1; }
tail -20 <<<"$O"
grep -q '^CRASH=0' <<<"$O" || { echo "app crashed"; exit 1; }
grep -q '^PHOSH_ALIVE=1' <<<"$O" || { echo "phosh not alive"; exit 1; }
grep -q '^ROOTFS2=0' <<<"$O" || { echo "rootfs2 still there"; exit 1; }
grep -q '^TR_LOCALE=1' <<<"$O" || { echo "tr locale removed"; exit 1; }
KB=$(grep -oP '^DATA_KB=\K[0-9]+' <<<"$O"); [ -n "$KB" ] && [ "$KB" -le 1782579 ] || { echo "too big: $KB KB"; exit 1; }
grep -rq 'path-exclude' scripts/ android/app/src/main || { echo "no dpkg excludes"; exit 1; }
P=docs/screens/T250-phone-after.png
[ -f $P ] && [ $(( $(date +%s) - $(stat -c %Y $P) )) -lt 3600 ] || { echo "png missing/stale"; exit 1; }
echo PASS
