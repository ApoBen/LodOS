#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
[ -f scripts/phone-phosh-gpu.sh ] || { echo "no script"; exit 1; }
O=$(timeout 40m bash scripts/phone-phosh-gpu.sh 2>&1) || { tail -60 <<<"$O"; echo "script rc!=0"; exit 1; }
tail -30 <<<"$O"
R=$(sed -n 's/^PHOC_GL_RENDERER=//p' <<<"$O" | tail -1); echo "renderer=$R"
grep -qi zink <<<"$R" && grep -qiE 'panvk|mali|g720' <<<"$R" || { echo "not zink/PanVK"; exit 1; }
grep -qiE 'llvmpipe|softpipe|lavapipe|swiftshader' <<<"$R" && { echo "sw renderer"; exit 1; }
grep -q '^PHOSH_ALIVE=1' <<<"$O" || { echo "phosh not alive"; exit 1; }
P=docs/screens/T202-phone-phosh-gpu.png
[ -f $P ] && [ $(( $(date +%s) - $(stat -c %Y $P) )) -lt 3600 ] || { echo "png missing/stale"; exit 1; }
python3 -I - "$P" <<'PY'
import sys, numpy as np
from PIL import Image
a=np.asarray(Image.open(sys.argv[1]).convert('L'),dtype=float)
b=int((a>180).sum()); print('std',round(a.std(),2),'bright',b); assert a.std()>5 and b>2000, 'flat/black'
PY
grep -q '## phosh GPU (T202)' docs/research/panvk-kbase.md || { echo "no doc section"; exit 1; }
echo PASS
