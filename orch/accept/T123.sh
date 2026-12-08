#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cmake -S native/lodos-fg -B build/lodos-fg -DCMAKE_BUILD_TYPE=Release >/tmp/T123.cmake.log 2>&1 || { tail -20 /tmp/T123.cmake.log; exit 1; }
cmake --build build/lodos-fg -j8 >/tmp/T123.build.log 2>&1 || { tail -20 /tmp/T123.build.log; exit 1; }
bash orch/accept/T112.sh >/tmp/T123.t112.log 2>&1 || { echo "T112 (move scene) regressed"; tail -20 /tmp/T123.t112.log; exit 1; }
LODOS_FG=1 LODOS_FG_FRAMEGEN=5 LODOS_FG_FLOW_LOG=1 PH_FRAMES=20 PH_PATTERN=move \
  VK_LAYER_PATH="$PWD/build/lodos-fg" VK_INSTANCE_LAYERS=VK_LAYER_LODOS_fg \
  timeout 3m build/lodos-fg/present_headless >/tmp/T123.run.log 2>&1 || { tail -30 /tmp/T123.run.log; exit 1; }
grep -qiE 'llvmpipe|swiftshader|lavapipe' /tmp/T123.run.log && { echo "software renderer"; exit 1; }
grep 'LODOS_FG flow' /tmp/T123.run.log | head -3
python3 -I - <<'PY'
import re
L=[l for l in open('/tmp/T123.run.log') if 'LODOS_FG flow' in l]
assert len(L)>=10, 'need >=10 flow lines, got %d'%len(L)
ok=0
for l in L:
    m=re.search(r'seq=(\d+).*moving=(\d+) mode_dx=(-?\d+) mode_dy=(-?\d+)',l)
    assert m, 'bad line: '+l
    s,mv,dx,dy=map(int,m.groups())
    if mv>0 and 12<=dx<=20 and -2<=dy<=2: ok+=1
print('flow lines',len(L),'good',ok)
assert ok>=5, 'expected >=5 frames with mode vector ~(+16,0)'
PY
# gray scene: no motion must be reported
LODOS_FG=1 LODOS_FG_FRAMEGEN=5 LODOS_FG_FLOW_LOG=1 PH_FRAMES=12 PH_PATTERN=gray \
  VK_LAYER_PATH="$PWD/build/lodos-fg" VK_INSTANCE_LAYERS=VK_LAYER_LODOS_fg \
  timeout 3m build/lodos-fg/present_headless >/tmp/T123.gray.log 2>&1
python3 -I -c "
import re;L=[l for l in open('/tmp/T123.gray.log') if 'LODOS_FG flow' in l];assert L,'no flow lines (gray)'
bad=[l for l in L if int(re.search(r'moving=(\d+)',l).group(1))>0];assert not bad,'gray reported motion: '+bad[0]"
grep -q 'LODOS_FG_FLOW_LOG' native/lodos-fg/README.md
echo PASS
