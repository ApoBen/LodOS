#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
grep -qi 'flip' patches/wlroots/README.md || { echo "README lacks flip doc"; exit 1; }
PHOC_RENDERER=pixman OUT_PNG=/tmp/T164-pix.png timeout 40m bash scripts/pc-phoc-gles.sh >/tmp/T164-pix.log 2>&1 || { tail -30 /tmp/T164-pix.log; exit 1; }
OUT_PNG=docs/screens/T164-zink.png timeout 40m bash scripts/pc-phoc-gles.sh >/tmp/T164-zink.log 2>&1 || { tail -30 /tmp/T164-zink.log; exit 1; }
grep -Eo 'PHOC_RENDERER=.*' /tmp/T164-zink.log | tail -1 | tee /dev/stderr | grep -q zink || { echo "not zink"; exit 1; }
python3 -I - /tmp/T164-pix.png docs/screens/T164-zink.png <<'PY'
import sys, numpy as np
from PIL import Image
a=np.asarray(Image.open(sys.argv[1]).convert('L'),dtype=float)
b=np.asarray(Image.open(sys.argv[2]).convert('L'),dtype=float)
assert a.shape==b.shape, (a.shape,b.shape)
assert b.std()>5, 'zink black/flat'
pa=a.mean(1); pb=b.mean(1)
def c(x,y): x=x-x.mean(); y=y-y.mean(); return float((x*y).sum()/((x*x).sum()*(y*y).sum())**.5)
up=c(pa,pb); fl=c(pa,pb[::-1]); print(f'corr upright={up:.3f} flipped={fl:.3f}')
assert up>0.8 and up>fl+0.1, 'zink output still flipped or mismatched'
PY
echo PASS
