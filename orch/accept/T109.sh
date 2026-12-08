#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cmake -S native/lodos-fg -B build/lodos-fg -DCMAKE_BUILD_TYPE=Release >/tmp/T109.cmake.log 2>&1 || { tail -20 /tmp/T109.cmake.log; exit 1; }
cmake --build build/lodos-fg -j8 >/tmp/T109.build.log 2>&1 || { tail -20 /tmp/T109.build.log; exit 1; }
bash orch/accept/T078.sh >/tmp/T109.t078.log 2>&1 || { echo "T078 regressed"; tail -20 /tmp/T109.t078.log; exit 1; }
LODOS_FG=1 LODOS_FG_STATS=1 LODOS_FG_FRAMEGEN=2 LODOS_FG_OUTPUT=1280x720 PH_FRAMES=40 PH_PATTERN=gray \
  VK_LAYER_PATH="$PWD/build/lodos-fg" VK_INSTANCE_LAYERS=VK_LAYER_LODOS_fg \
  timeout 3m build/lodos-fg/present_headless >/tmp/T109.log 2>&1 || { tail -20 /tmp/T109.log; exit 1; }
! grep -qiE 'llvmpipe|swiftshader|lavapipe' /tmp/T109.log
python3 -I - <<'PY'
import re
t=open('/tmp/T109.log').read()
s=re.findall(r'LODOS_FG stats fsr_ms=([0-9.]+) insert_ms=([0-9.]+) n=(\d+)',t)
assert len(s)>=2, ('stats lines',len(s))
f=[float(a) for a,_,_ in s]; i=[float(b) for _,b,_ in s]
assert all(0<x<50 for x in f), f
assert all(0<x<50 for x in i), i
assert len(set(f))>1 or len(set(i))>1, 'constant values = fake'
print('fsr_ms',f,'insert_ms',i)
PY
LODOS_FG=1 PH_FRAMES=10 PH_PATTERN=gray VK_LAYER_PATH="$PWD/build/lodos-fg" VK_INSTANCE_LAYERS=VK_LAYER_LODOS_fg \
  timeout 3m build/lodos-fg/present_headless >/tmp/T109.off.log 2>&1
! grep -q 'LODOS_FG stats' /tmp/T109.off.log
echo PASS
