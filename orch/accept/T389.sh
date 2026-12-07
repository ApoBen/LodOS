#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -qE 'getBoolean\(KEY_ZERO_COPY, *true\)' android/app/src/main/java/org/lodos/app/settings/LodosSettings.kt || { echo "zeroCopy default not true"; exit 1; }
grep -qE 'zeroCopy: Boolean = true' android/app/src/main/java/org/lodos/app/settings/LodosSettings.kt || { echo "LodosSettings data default not true"; exit 1; }
grep -q 'LODOS_WL_STATS' native/lodos-wl/src/*.rs || { echo "no LODOS_WL_STATS counter"; exit 1; }
O=$(timeout 50m bash scripts/phone-app-zc.sh 2>&1) || { tail -60 <<<"$O"; echo "rc!=0"; exit 1; }
tail -10 <<<"$O"
grep -q '^CRASH=0' <<<"$O" || { echo crash; exit 1; }
z=$(grep -oP '^APP_ZC_DMABUF=\K[0-9]+' <<<"$O"); m=$(grep -oP '^APP_SHM_COPY=\K[0-9]+' <<<"$O"); f=$(grep -oP '^FPS_APP=\K[0-9.]+' <<<"$O")
python3 -c "z,m,f=int('${z:-0}'),int('${m:-1}'),float('${f:-0}');print(f'dmabuf={z} shm={m} fps={f}');assert z>=300 and m==0 and f>=60"
P=docs/screens/T389-app-zc.png; [ -f $P ] && [ $(( $(date +%s) - $(stat -c %Y $P) )) -lt 7200 ] || { echo "$P missing/stale"; exit 1; }
sed -n '/^## T389 app zero-copy/,/^## /p' docs/research/phone-zero-copy.md | grep -q 'COPIES_REMOVED=' || { echo "doc section missing"; exit 1; }
echo PASS
# user 12-03: UI scroll on zero-copy path must be >=60 FPS
s=$(sed -n '/^## App zero-copy scroll T389/,/^## [^A]/p' docs/research/phone-zero-copy.md | grep -oE 'APP_SCROLL_FPS=[0-9]+' | tail -1 | cut -d= -f2)
[ -n "$s" ] && [ "$s" -ge 60 ] || { echo "FAIL zero-copy scroll fps=${s:-none} < 60"; exit 1; }
echo "SCROLL PASS $s"
