#!/bin/bash
set -o pipefail; export LC_ALL=C; R=$(git rev-parse --show-toplevel); cd "$R/native/lodos-wl"
grep -rq 'LODOS_AHB_WSI_SOCK' src/ || { echo "env not read"; exit 1; }
grep -rq 'AHB_WSI_LISTEN' src/ || { echo "no listen log"; exit 1; }
O=$(timeout 1200 cargo test --locked --features headless 2>&1); echo "$O" | grep -E 'test result|^error' | head -5
grep -q FAILED <<<"$O" && exit 1; grep -q '^error' <<<"$O" && exit 1
n=$(grep -oE 'test result: ok\. [0-9]+ passed' <<<"$O" | awk '{s+=$4} END{print s+0}'); [ "$n" -ge 60 ] || { echo "tests $n"; exit 1; }
cd "$R"; E=$(timeout 300 bash scripts/ahb-e2e-test.sh 2>&1); echo "$E" | tail -4
grep -q 'AHB_WSI_E2E_LODOSWL OK' <<<"$E" || { echo "no real-binary e2e"; exit 1; }
echo PASS
