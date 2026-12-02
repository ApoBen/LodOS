#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
S=native/lodos-wl
for p in viewporter relative_pointer pointer_constraints presentation; do grep -rqi "$p" $S/src || { echo "FAIL missing $p"; exit 1; }; done
grep -rq 'LODOS_WL_KIOSK' $S/src || { echo FAIL kiosk; exit 1; }
grep -rqiE 'viewporter|presentation' $S/tests || { echo "FAIL no globals test"; exit 1; }
grep -rqi 'kiosk' $S/tests || { echo "FAIL no kiosk test"; exit 1; }
cd $S && timeout 30m cargo test --features headless 2>&1 | tail -15 | tee /dev/stderr | grep -q 'test result: ok' || { echo FAIL tests; exit 1; }
echo PASS
