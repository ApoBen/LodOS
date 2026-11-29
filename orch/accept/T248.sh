#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
source orch/env.sh
[ -f scripts/phone-gnome-shell.sh ] || { echo "no script"; exit 1; }
O=$(timeout 45m bash scripts/phone-gnome-shell.sh 2>&1) || { tail -60 <<<"$O"; echo "rc!=0"; exit 1; }
tail -25 <<<"$O"
grep -q '^CRASH=0' <<<"$O" || { echo "app crashed"; exit 1; }
grep -q '^GNOME_SHELL_ALIVE=1' <<<"$O" || { echo "gnome-shell not alive"; exit 1; }
grep -q '^OVERVIEW_JS_ERRORS=0' <<<"$O" || { echo "shell JS errors"; exit 1; }
grep -q 'gnome-shell' android/app/src/main/java/org/lodos/app/session/GuestSessionService.kt || { echo "no session mode"; exit 1; }
P=docs/screens/T248-phone-gnome-shell.png
[ -f $P ] && [ $(( $(date +%s) - $(stat -c %Y $P) )) -lt 3600 ] || { echo "png missing/stale"; exit 1; }
python3 -I - "$P" <<'PY'
import sys, numpy as np
from PIL import Image
a=np.asarray(Image.open(sys.argv[1]).convert('L'),dtype=float)
h=a.shape[0]; print('std',round(a.std(),2)); assert a.std()>5
assert a[int(h*0.75):].std()>2, 'bottom area empty (crop/size wrong)'
PY
echo PASS
