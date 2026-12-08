#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
cmake -S native/lodos-fg/flow-gpu -B build/lodos-fg-flow-gpu -DCMAKE_BUILD_TYPE=Release >/tmp/T085.cmake.log 2>&1 || { tail -20 /tmp/T085.cmake.log; exit 1; }
cmake --build build/lodos-fg-flow-gpu -j8 >/tmp/T085.build.log 2>&1 || { tail -20 /tmp/T085.build.log; exit 1; }
timeout 3m build/lodos-fg-flow-gpu/test_flow_gpu 2>&1 | tee /tmp/T085.log
for c in a b c d; do grep -q "gpu $c ok" /tmp/T085.log || { echo "missing gpu $c"; exit 1; }; done
grep -qiE 'llvmpipe|swiftshader|lavapipe' /tmp/T085.log && { echo "software device"; exit 1; }
grep -qiE 'arc|intel|nvidia|amd|radeon' /tmp/T085.log || { echo "no GPU name"; exit 1; }
grep -q 'FLOW_GPU PASS' /tmp/T085.log
echo PASS
