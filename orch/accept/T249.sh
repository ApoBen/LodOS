#!/bin/bash
set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
D=$(timeout 300 bash scripts/ahb-e2e-test.sh 2>&1) || { echo "$D" | tail -5; echo "default mode broke"; exit 1; }
E=$(timeout 300 bash scripts/ahb-e2e-test.sh --lodos-wl 2>&1); rc=$?; echo "$E" | tail -6
[ $rc -eq 0 ] || { echo "lodos-wl mode rc=$rc"; exit 1; }
grep -q '^AHB_WSI_E2E_LODOSWL OK' <<<"$E" || { echo "no real-binary e2e"; exit 1; }
grep -q 'ahb-mock-server' <(sed -n '/--lodos-wl/,/AHB_WSI_E2E_LODOSWL/p' scripts/ahb-e2e-test.sh) && { echo "lodos-wl mode uses mock server"; exit 1; }
echo PASS
