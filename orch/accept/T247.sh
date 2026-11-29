#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
[ -f scripts/pc-gnome-shell-spike.sh ] || { echo "no script"; exit 1; }
O=$(timeout 30m bash scripts/pc-gnome-shell-spike.sh 2>&1) || { tail -60 <<<"$O"; echo "rc!=0"; exit 1; }
tail -20 <<<"$O"
grep -qE '^GNOME_SHELL_PATH=(A|B)' <<<"$O" || { echo "no path"; exit 1; }
grep -qE '^GNOME_SHELL_VERSION=[0-9]+' <<<"$O" || { echo "no version"; exit 1; }
P=docs/screens/T247-gnome-shell.png
[ -f $P ] && [ $(( $(date +%s) - $(stat -c %Y $P) )) -lt 3600 ] || { echo "png missing/stale"; exit 1; }
python3 -I - "$P" <<'PY'
import sys, numpy as np
from PIL import Image
a=np.asarray(Image.open(sys.argv[1]).convert('L'),dtype=float); print('std',round(a.std(),2)); assert a.std()>5
PY
[ -s docs/research/gnome-shell-path.md ] || { echo "no doc"; exit 1; }
echo PASS
