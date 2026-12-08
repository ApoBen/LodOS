#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
cmake -S native/lodos-fg/flow -B build/lodos-fg-flow -DCMAKE_BUILD_TYPE=Release >/tmp/T081.cmake.log 2>&1 || { tail -20 /tmp/T081.cmake.log; exit 1; }
cmake --build build/lodos-fg-flow -j8 >/tmp/T081.build.log 2>&1 || { tail -20 /tmp/T081.build.log; exit 1; }
timeout 2m build/lodos-fg-flow/test_flow 2>&1 | tee /tmp/T081.log
for c in a b c d; do grep -q "case $c ok" /tmp/T081.log || { echo "missing case $c"; exit 1; }; done
grep -q 'FLOW_REF PASS' /tmp/T081.log
! grep -rqi 'vulkan\.h' native/lodos-fg/flow
[ -f native/lodos-fg/flow/README.md ]
echo PASS
