#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
cmake -S native/lodos-fg/flow -B build/lodos-fg-flow -DCMAKE_BUILD_TYPE=Release >/tmp/T083.cmake.log 2>&1 || { tail -20 /tmp/T083.cmake.log; exit 1; }
cmake --build build/lodos-fg-flow -j8 >/tmp/T083.build.log 2>&1 || { tail -20 /tmp/T083.build.log; exit 1; }
timeout 2m build/lodos-fg-flow/test_flow 2>&1 | grep -q 'FLOW_REF PASS' || { echo "test_flow regressed"; exit 1; }
timeout 3m build/lodos-fg-flow/test_mid 2>&1 | tee /tmp/T083.log
for c in a b c d; do grep -q "mid $c ok" /tmp/T083.log || { echo "missing mid $c"; exit 1; }; done
grep -q 'MID_REF PASS' /tmp/T083.log
! grep -rqi 'vulkan\.h' native/lodos-fg/flow
grep -qi 'midpoint' native/lodos-fg/flow/README.md
echo PASS
