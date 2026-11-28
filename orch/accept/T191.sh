#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
[ -n "${TABLET_SERIAL:-}" ] || { echo "no TABLET_SERIAL"; exit 1; }
grep -q 'PHOC_RENDERER' scripts/tablet-phoc-gpu.sh || { echo "no pixman option"; exit 1; }
PHOC_RENDERER=pixman OUT_PNG=/tmp/T191-pix.png timeout 40m bash scripts/tablet-phoc-gpu.sh >/tmp/T191-pix.log 2>&1 || { tail -40 /tmp/T191-pix.log; echo "pixman run failed"; exit 1; }
OUT_PNG=docs/screens/T191-tablet-zink.png timeout 40m bash scripts/tablet-phoc-gpu.sh >/tmp/T191-zink.log 2>&1 || { tail -40 /tmp/T191-zink.log; echo "zink run failed"; exit 1; }
R=$(sed -n 's/^PHOC_GL_RENDERER=//p' /tmp/T191-zink.log | tail -1); echo "renderer=$R"
grep -qi zink <<<"$R" && grep -qiE 'turnip|adreno' <<<"$R" || { echo "zink run not on Turnip"; exit 1; }
grep -qiE 'llvmpipe|softpipe|lavapipe' <<<"$R" && { echo "sw renderer"; exit 1; }
python3 -I - /tmp/T191-pix.png docs/screens/T191-tablet-zink.png <<'PY'
import sys, numpy as np
from PIL import Image
a=np.asarray(Image.open(sys.argv[1]).convert('L'),dtype=float)
b=np.asarray(Image.open(sys.argv[2]).convert('L'),dtype=float)
assert a.shape==b.shape, (a.shape,b.shape)
assert a.std()>5 and b.std()>5, 'flat/black frame'
pa=a.mean(1); pb=b.mean(1)
def c(x,y): x=x-x.mean(); y=y-y.mean(); return float((x*y).sum()/((x*x).sum()*(y*y).sum())**.5)
up=c(pa,pb); fl=c(pa,pb[::-1]); print(f'corr upright={up:.3f} flipped={fl:.3f}')
assert up>0.8 and up>fl+0.1, 'zink still flipped or mismatched'
PY
grep -q '## y-flip (T191)' docs/research/turnip-tablet.md || { echo "no doc section"; exit 1; }
echo PASS
