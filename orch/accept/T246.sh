#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
source orch/env.sh
[ -f scripts/phone-phosh-home-look.sh ] || { echo "no script"; exit 1; }
O=$(timeout 40m bash scripts/phone-phosh-home-look.sh 2>&1) || { tail -60 <<<"$O"; echo "script rc!=0"; exit 1; }
tail -30 <<<"$O"
grep -q '^CRASH=0' <<<"$O" || { echo "app crashed"; exit 1; }
F=$(sed -n 's/^FAVORITES=//p' <<<"$O" | tail -1); echo "fav=$F"
n=$(grep -o "\.desktop'" <<<"$F" | wc -l); [ "$n" -ge 4 ] || { echo "favorites<4 ($n)"; exit 1; }
grep -q "prefer-dark" <<<"$(sed -n 's/^COLOR_SCHEME=//p' <<<"$O")" || { echo "not dark"; exit 1; }
A=$(sed -n 's/^ANDROID_TZ=//p' <<<"$O" | tail -1 | tr -d '\r'); G=$(sed -n 's/^GUEST_TZ=//p' <<<"$O" | tail -1)
[ -n "$A" ] || { echo "no android tz"; exit 1; }
ao=$(TZ="$A" date +%z); grep -q -- "$ao" <<<"$G" || grep -q -- "$A" <<<"$G" || { echo "guest tz '$G' != android '$A' ($ao)"; exit 1; }
grep -q 'RECEIVER_EXPORTED' android/app/src/main/java/org/lodos/app/DisplayActivity.kt || { echo "crash fix removed"; exit 1; }
P=docs/screens/T246-phone-home.png
[ -f $P ] && [ $(( $(date +%s) - $(stat -c %Y $P) )) -lt 3600 ] || { echo "png missing/stale"; exit 1; }
python3 -I - "$P" <<'PY'
import sys, numpy as np
from PIL import Image
a=np.asarray(Image.open(sys.argv[1]).convert('L'),dtype=float)
print('std',round(a.std(),2)); assert a.std()>5, 'flat'
PY
echo PASS
