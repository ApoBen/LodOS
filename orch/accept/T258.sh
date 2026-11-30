#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
grep -q 'GUEST_SUM slot=' native/vk-bridge/tests/ahb_e2e_client.c || { echo "client prints no sum"; exit 1; }
grep -q 'AHB_WSI_PIXELS_MATCH' scripts/ahb-e2e-test.sh || { echo "script never compares"; exit 1; }
O=$(timeout 900 bash scripts/ahb-e2e-test.sh --lodos-wl 2>&1); echo "$O" | tail -6
grep -qE 'AHB_WSI_PIXELS_MATCH sum=[0-9a-f]{16}' <<<"$O" || { echo "no pixel match"; exit 1; }
s=$(grep -oE 'AHB_WSI_PIXELS_MATCH sum=[0-9a-f]{16}' <<<"$O" | grep -oE '[0-9a-f]{16}$')
[ "$s" != "cbf29ce484222325" ] && [ "$s" != "0000000000000000" ] || { echo "sum is empty-input value"; exit 1; }
grep -q 'AHB_WSI_E2E_LODOSWL OK' <<<"$O" || { echo "e2e not ok"; exit 1; }
# default mock mode still works
O2=$(timeout 900 bash scripts/ahb-e2e-test.sh 2>&1); grep -q 'E2E_CLIENT OK frames=9' <<<"$O2" || { echo "mock mode regressed"; echo "$O2" | tail -5; exit 1; }
echo PASS
