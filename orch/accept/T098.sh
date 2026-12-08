#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cmake -S native/lodos-fg -B build/lodos-fg -DCMAKE_BUILD_TYPE=Release >/tmp/T098.cmake.log 2>&1 || { tail -20 /tmp/T098.cmake.log; exit 1; }
cmake --build build/lodos-fg -j8 >/tmp/T098.build.log 2>&1 || { tail -20 /tmp/T098.build.log; exit 1; }
bash orch/accept/T078.sh >/tmp/T098.t078.log 2>&1 || { echo "T078 regressed"; tail -20 /tmp/T098.t078.log; exit 1; }
run(){
  rm -f /tmp/T098_s$1.png
  LODOS_FG=1 LODOS_FG_FRAMEGEN=1 PH_FRAMES=20 PH_PATTERN=gray LODOS_FG_DUMP=/tmp/T098_s$1.png LODOS_FG_DUMP_SEQ=$1 \
    VK_LAYER_PATH="$PWD/build/lodos-fg" VK_INSTANCE_LAYERS=VK_LAYER_LODOS_fg \
    timeout 3m build/lodos-fg/present_headless 2>&1 | tee /tmp/T098_s$1.log >/dev/null
}
run 0
! grep -qiE 'llvmpipe|swiftshader|lavapipe' /tmp/T098_s0.log
for s in 9 10 11; do run $s; done
python3 -I - <<'PY'
import re
from PIL import Image
t=open('/tmp/T098_s0.log').read()
k=re.findall(r'LODOS_FG present seq=(\d+) kind=([RD])',t)
kinds=''.join(x[1] for x in k)
assert kinds.count('R')>=20 and kinds.count('D')>=18, kinds
assert 'DD' not in kinds and kinds.startswith('R'), kinds
d=re.findall(r'LODOS_FG downstream_presents=(\d+)',t); assert d and int(d[-1])>=len(kinds), ('downstream',d,len(kinds))
ka={int(a):b for a,b in k}
assert ka.get(9)=='R' and ka.get(10)=='D' and ka.get(11)=='R', 'seq 9/10/11 must be R/D/R'
def c(p):
    im=Image.open(p).convert('L'); w,h=im.size
    v=[im.getpixel((w*x//8,h*y//8)) for x in range(2,7) for y in range(2,7)]
    return sum(v)/len(v)
a,m,b=c('/tmp/T098_s9.png'),c('/tmp/T098_s10.png'),c('/tmp/T098_s11.png')
print('gray R=%.1f D=%.1f R=%.1f'%(a,m,b))
assert abs(b-a)>=6, 'R frames must differ'
assert abs(m-a)<=1.5, 'D must equal previous R'
PY
echo PASS
