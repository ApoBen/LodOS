set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cmake -S native/lodos-fg -B build/lodos-fg -DCMAKE_BUILD_TYPE=Release >/tmp/T093.cmake.log 2>&1 || { tail -20 /tmp/T093.cmake.log; exit 1; }
cmake --build build/lodos-fg -j8 >/tmp/T093.build.log 2>&1 || { tail -20 /tmp/T093.build.log; exit 1; }
bash orch/accept/T078.sh >/tmp/T093.t078.log 2>&1 || { echo "T078 regressed"; tail -20 /tmp/T093.t078.log; exit 1; }
LODOS_FG=1 LODOS_FG_FRAMEGEN=1 PH_FRAMES=20 VK_LAYER_PATH="$PWD/build/lodos-fg" VK_INSTANCE_LAYERS=VK_LAYER_LODOS_fg \
  timeout 3m build/lodos-fg/present_headless 2>&1 | tee /tmp/T093.log >/dev/null
! grep -qiE 'llvmpipe|swiftshader|lavapipe' /tmp/T093.log
python3 -I - /tmp/T093.log <<'PY'
import re,sys
k=re.findall(r'LODOS_FG present seq=(\d+) kind=([RM])',open(sys.argv[1]).read())
kinds=''.join(x[1] for x in k)
assert kinds.count('R')>=20, kinds
assert kinds.count('M')>=18, kinds
assert 'MM' not in kinds and kinds.startswith('R'), kinds
s=[int(x[0]) for x in k]; assert s==sorted(s), 'seq order'
print('FG order ok', kinds[:12])
PY
echo PASS
