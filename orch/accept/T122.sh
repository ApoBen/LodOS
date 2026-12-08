#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cmake -S native/lodos-fg -B build/lodos-fg -DCMAKE_BUILD_TYPE=Release >/tmp/T122.cmake.log 2>&1 || { tail -20 /tmp/T122.cmake.log; exit 1; }
cmake --build build/lodos-fg -j8 >/tmp/T122.build.log 2>&1 || { tail -20 /tmp/T122.build.log; exit 1; }
test -f native/lodos-fg/src/fg_flow.h
! grep -nE '(^|[^>.a-zA-Z_])vk(Create|Cmd|Allocate|Map|Queue|Update|Destroy)[A-Za-z]*\(' native/lodos-fg/src/fg_flow.c || { echo "global vk* call in fg_flow.c (D25)"; exit 1; }
timeout 3m build/lodos-fg/fg_flow_test >/tmp/T122.run.log 2>&1 || { tail -30 /tmp/T122.run.log; exit 1; }
grep -qiE 'llvmpipe|swiftshader|lavapipe' /tmp/T122.run.log && { echo "software renderer"; exit 1; }
grep FGFLOW /tmp/T122.run.log
python3 -I - <<'PY'
import re
t=open('/tmp/T122.run.log').read()
m=re.search(r'FGFLOW move blocks=(\d+) moving=(\d+) mode=(-?\d+),(-?\d+)',t); assert m,'no move line'
b,mv,dx,dy=map(int,m.groups()); assert b>0 and mv>0 and 12<=dx<=20 and abs(dy)<=2,(b,mv,dx,dy)
g=re.search(r'FGFLOW gray moving=(\d+)',t); assert g and int(g.group(1))==0,'gray moved'
assert 'FGFLOW PASS' in t
PY
f=$(find build/lodos-fg -name test_flow_gpu -type f -perm -u+x | head -1)
if [ -n "$f" ]; then timeout 3m "$f" >/tmp/T122.tfg.log 2>&1 || { echo "test_flow_gpu regressed"; tail -10 /tmp/T122.tfg.log; exit 1; }; fi
echo PASS
