#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cmake -S native/lodos-fg -B build/lodos-fg -DCMAKE_BUILD_TYPE=Release >/tmp/T112.cmake.log 2>&1 || { tail -20 /tmp/T112.cmake.log; exit 1; }
cmake --build build/lodos-fg -j8 >/tmp/T112.build.log 2>&1 || { tail -20 /tmp/T112.build.log; exit 1; }
bash orch/accept/T093.sh >/tmp/T112.t093.log 2>&1 || { echo "T093 (gray blend) regressed"; tail -20 /tmp/T112.t093.log; exit 1; }
run(){ rm -f /tmp/T112_s$1.png
  LODOS_FG=1 LODOS_FG_FRAMEGEN=3 PH_FRAMES=20 PH_PATTERN=move LODOS_FG_DUMP=/tmp/T112_s$1.png LODOS_FG_DUMP_SEQ=$1 \
    VK_LAYER_PATH="$PWD/build/lodos-fg" VK_INSTANCE_LAYERS=VK_LAYER_LODOS_fg \
    timeout 3m build/lodos-fg/present_headless >/tmp/T112_s$1.log 2>&1; }
for s in 9 10 11; do run $s; done
grep -qiE 'llvmpipe|swiftshader|lavapipe' /tmp/T112_s9.log && { echo "software renderer"; exit 1; }
python3 -I - <<'PY'
from PIL import Image
def load(p):
    im=Image.open(p).convert('L'); return im,im.size
def bright(p):
    im,(w,h)=load(p); xs=[];
    for y in range(0,h,2):
        for x in range(0,w,2):
            if im.getpixel((x,y))>150: xs.append(x)
    assert xs, p+' no square'
    return sum(xs)/len(xs), w
a,w=bright('/tmp/T112_s9.png'); b,_=bright('/tmp/T112_s11.png')
import re
aw=int(re.search(r'app extent (\d+)x',open('/tmp/T112_s9.log').read()).group(1)); sc=w/float(aw); sh=(b-a)/sc
print('R9 cx=%.1f R11 cx=%.1f shift(app px)=%.1f'%(a,b,sh))
assert 10<=sh<=22, 'square must move ~16px per real frame'
im,(w,h)=load('/tmp/T112_s10.png')
ghost=sum(1 for y in range(0,h,2) for x in range(0,w,2) if 70<=im.getpixel((x,y))<=130)
full=sum(1 for y in range(0,h,2) for x in range(0,w,2) if im.getpixel((x,y))>150)
print('M blend: full=%d ghost=%d (baseline; warp should drive ghost->~0)'%(full,ghost))
assert full>0 and ghost>0, 'blend baseline should show half-bright ghost strips'
PY
grep -q 'PH_PATTERN' native/lodos-fg/README.md
echo PASS
