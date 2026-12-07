#!/bin/bash
# user 12-03 22:25: Hades playable TODAY, 1280x720, >=60 FPS. Measured by script, not written into docs.
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 40m bash scripts/hades.sh --measure 2>&1) || { tail -30 <<<"$O"; echo "hades.sh failed"; exit 1; }
tail -12 <<<"$O"
v(){ grep -oE "^$1=[^ ]+" <<<"$O" | tail -1 | cut -d= -f2; }
[ "$(v RES)" = 1280x720 ] || { echo "RES must be 1280x720 (got $(v RES))"; exit 1; }
[ "$(v RUN_S)" -ge 60 ] 2>/dev/null || { echo "ran <60s without crash"; exit 1; }
grep -qiE '^GPU=.*(mali|g720)' <<<"$O" || { echo "not on Mali GPU"; exit 1; }
grep -qiE '^GPU=.*(llvmpipe|swiftshader|softpipe)' <<<"$O" && { echo "software renderer"; exit 1; }
python3 -c "a=float('$(v FPS_AVG)');m=float('$(v FPS_1PCT_LOW)');print('avg',a,'1%low',m);assert a>=60,'avg fps <60'"
grep -qE '^FPS_SOURCE=.+' <<<"$O" || { echo "no FPS_SOURCE (which counter measured it)"; exit 1; }
P=docs/screens/T410-hades.png; [ -s $P ] || { echo "no screenshot"; exit 1; }
python3 - $P <<'PY'
import sys; from PIL import Image, ImageStat
s=ImageStat.Stat(Image.open(sys.argv[1]).convert('L')); assert s.mean[0]>15 and s.stddev[0]>8, 'blank'
PY
echo PASS
