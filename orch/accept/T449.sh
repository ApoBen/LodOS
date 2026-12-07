#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 30m bash scripts/phone-game-scale-test.sh 2>&1) || { tail -30 <<<"$O"; echo "script failed"; exit 1; }
grep -E '^(BAR_|ASPECT_|TOUCH_)' <<<"$O" | tail -12
! grep -niE 'hades' android/app/src/main/java/org/lodos/app/GameActivity.kt || { echo "Hades-specific code in GameActivity"; exit 1; }
for R in 1280x720 1024x768; do
  W=${R%x*}; H=${R#*x}
  l=$(grep -oP "^BAR_LEFT_PX_$R=\K[0-9]+" <<<"$O"); r=$(grep -oP "^BAR_RIGHT_PX_$R=\K[0-9]+" <<<"$O")
  [ -n "$l" ] && [ -n "$r" ] && [ $(( l>r ? l-r : r-l )) -le 6 ] || { echo "$R bars not equal L=$l R=$r"; exit 1; }
  a=$(grep -oP "^ASPECT_$R=\K[0-9.]+" <<<"$O")
  awk -v a="$a" -v w=$W -v h=$H -v d=2.223 'BEGIN{t=w/h; exit !((a>t-0.02&&a<t+0.02)||(a>d-0.03&&a<d+0.03))}' || { echo "$R aspect $a"; exit 1; }
  e=$(grep -oP "^TOUCH_MAX_ERR_PX_$R=\K[0-9]+" <<<"$O"); [ -n "$e" ] && [ "$e" -le 6 ] || { echo "$R touch error ${e}px"; exit 1; }
  [ -s docs/screens/T449-game-$R.png ] || { echo "no screenshot $R"; exit 1; }
done
echo PASS
