#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
cmake -S native/lodos-fg -B build/lodos-fg -DCMAKE_BUILD_TYPE=Release >/tmp/T130.cmake.log 2>&1 || { tail -20 /tmp/T130.cmake.log; exit 1; }
cmake --build build/lodos-fg -j8 >/tmp/T130.build.log 2>&1 || { tail -20 /tmp/T130.build.log; exit 1; }
bash orch/accept/T112.sh >/tmp/T130.t112.log 2>&1 || { echo "T112 regressed"; tail -20 /tmp/T130.t112.log; exit 1; }
run() { local t0 t1; t0=$(date +%s.%N); env LODOS_FG=1 PH_FRAMES=60 PH_PATTERN=gray VK_LAYER_PATH="$PWD/build/lodos-fg" VK_INSTANCE_LAYERS=VK_LAYER_LODOS_fg "$@" timeout 3m build/lodos-fg/present_headless >/tmp/T130.run.log 2>&1 || { tail -20 /tmp/T130.run.log; exit 1; }; t1=$(date +%s.%N); grep -qiE 'llvmpipe|swiftshader|lavapipe' /tmp/T130.run.log && { echo "software renderer"; exit 1; }; python3 -c "print('%.3f'%($t1-$t0))"; }
u=$(run); echo "uncapped 60f: ${u}s"
c=$(run LODOS_FG_FPS_CAP=30 LODOS_FG_STATS=1); echo "cap30 60f: ${c}s"; cp /tmp/T130.run.log /tmp/T130.c.log; grep 'LODOS_FG pace' /tmp/T130.c.log
echo 20 > /tmp/T130.fps
f=$(run LODOS_FG_FPS_CAP=30 LODOS_FG_FPS_FILE=/tmp/T130.fps); echo "file20 60f: ${f}s"
python3 -I -c "
u,c,f=$u,$c,$f
assert 1.7<=c<=2.5, 'cap30 60 frames should take ~2s, got %.2f'%c
assert 2.6<=f<=3.5, 'file=20 60 frames should take ~3s, got %.2f'%f
assert c>u+0.5, 'cap had no effect'
print('ok')"
grep -q 'LODOS_FG_FPS_CAP' native/lodos-fg/README.md && grep -q 'LODOS_FG_FPS_FILE' native/lodos-fg/README.md
fps=$(grep 'LODOS_FG pace' /tmp/T130.c.log | tail -1 | sed 's/.*fps=//'); echo "stats fps=$fps"
python3 -I -c "import sys; v=float('${fps:-0}'); sys.exit(0 if 27<=v<=33 else 1)" || { echo "pace stats fps out of 27..33"; exit 1; }
echo PASS
