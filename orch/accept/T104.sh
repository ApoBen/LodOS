#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
for f in luma.comp pyramid.comp; do test -s native/lodos-fg/flow-gpu/$f || { echo "missing $f"; exit 1; }; done
bash orch/accept/T085.sh >/tmp/T104.t085.log 2>&1 || { echo "T085 regressed"; tail -20 /tmp/T104.t085.log; exit 1; }
cp /tmp/T085.log /tmp/T104.log
grep -q 'gpu_stages=luma,pyramid,flow' /tmp/T104.log
grep -qE 'total_ms=[0-9.]+' /tmp/T104.log
python3 -I - <<'PY'
import re
t=open('/tmp/T104.log').read()
l=re.findall(r'luma maxdiff=(\d+)',t); p=re.findall(r'pyramid level=(\d+) maxdiff=(\d+)',t)
assert l and all(int(x)<=1 for x in l), ('luma',l)
assert len({a for a,_ in p})>=2 and all(int(b)<=1 for _,b in p), ('pyr',p)
print('luma',l,'pyr',p)
PY
echo PASS
