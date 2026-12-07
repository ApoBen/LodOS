#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
[ -x scripts/phone-startup-timeline.sh ] || { echo "no script"; exit 1; }
grep -qE '^ROOT_CAUSE=.{25,}' orch/tasks/T433.md || { echo "no concrete ROOT_CAUSE line in NOTES"; exit 1; }
O=$(timeout 15m bash scripts/phone-startup-timeline.sh 2>&1) || { tail -30 <<<"$O"; echo "script failed"; exit 1; }
tail -15 <<<"$O"
v(){ grep -oE "^$1=-?[0-9]+" <<<"$O" | tail -1 | cut -d= -f2; }
R=$(v T_PHOSH_READY); F=$(v T_FIRST_PRESENT); H=$(v OVERLAY_HIDDEN_MS); P=$(v PRESENTS_IN_10S_AFTER_READY)
[ -n "$R" ] && [ -n "$F" ] && [ -n "$H" ] && [ -n "$P" ] || { echo "missing keys"; exit 1; }
python3 -c "r,f,h,p=$R,$F,$H,$P;print('ready',r,'first',f,'gap',f-r,'overlay',h,'presents',p);assert 0<=f-r<=2000 and 0<h<=15000 and p>=1"
echo PASS
