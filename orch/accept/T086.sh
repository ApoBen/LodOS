#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
cmake -S native/lodos-fg/flow-gpu -B build/lodos-fg-flow-gpu -DCMAKE_BUILD_TYPE=Release >/tmp/T086.cmake.log 2>&1 || { tail -20 /tmp/T086.cmake.log; exit 1; }
cmake --build build/lodos-fg-flow-gpu -j8 >/tmp/T086.build.log 2>&1 || { tail -20 /tmp/T086.build.log; exit 1; }
timeout 3m build/lodos-fg-flow-gpu/test_flow_gpu 2>&1 | grep -q 'FLOW_GPU PASS' || { echo "test_flow_gpu regressed"; exit 1; }
timeout 3m build/lodos-fg-flow-gpu/test_mid_gpu 2>&1 | tee /tmp/T086.log
for c in a b c d; do grep -q "midgpu $c ok" /tmp/T086.log || { echo "missing midgpu $c"; exit 1; }; done
python3 -I -c "
import re,sys
v=[float(x) for x in re.findall(r'psnr_vs_cpu=([0-9.]+|inf)',open('/tmp/T086.log').read().replace('inf','999'))]
assert len(v)>=4 and min(v)>=40, v"
grep -qiE 'llvmpipe|swiftshader|lavapipe' /tmp/T086.log && { echo "software device"; exit 1; }
grep -qiE 'arc|intel|nvidia|amd|radeon' /tmp/T086.log || { echo "no GPU name"; exit 1; }
grep -q 'MID_GPU PASS' /tmp/T086.log
echo PASS
