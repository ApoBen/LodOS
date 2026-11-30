#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
D=native/vk-bridge/icd; T=native/vk-bridge/tests/test_wsi_ahb_swap.c
grep -qE 'void \*map\[AHB_WSI_CLIENT_MAX_SLOTS\]' $D/wsi_ahb_swap.h || { echo "no map[] in struct"; exit 1; }
WB=$(awk '/^int wsi_ahb_swap_write\(/{f=1} f{print} f&&/^}/{exit}' $D/wsi_ahb_swap.c)
[ -n "$WB" ] || { echo "write fn not found"; exit 1; }
grep -qE '\bmmap\(|\bmunmap\(' <<<"$WB" && { echo "write still maps per call"; exit 1; }
grep -qF 'map[idx]' <<<"$WB" || { echo "write does not use cached map"; exit 1; }
DB=$(awk '/^void wsi_ahb_swap_destroy\(/{f=1} f{print} f&&/^}/{exit}' $D/wsi_ahb_swap.c)
grep -q 'munmap(' <<<"$DB" || { echo "destroy does not unmap"; exit 1; }
grep -q 'MOCK_PADDED_STRIDE' $T || { echo "no padded stride mock"; exit 1; }
grep -qE '255u?\) *& *~ *255' $T || { echo "padded stride not 256-aligned"; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT
cc -std=c11 -Wall -Wextra -Werror -D_GNU_SOURCE -pthread -I$D $T $D/wsi_ahb_swap.c $D/ahb_wsi_select.c $D/ahb_wsi_client.c $D/ahb_wsi_proto.c -o $W/t
out=$(timeout 60 $W/t 2>&1); echo "$out" | tail -3
n=$(grep -oE 'WSI_AHB_SWAP_TESTS OK [0-9]+' <<<"$out" | grep -oE '[0-9]+$')
[ -n "$n" ] && [ "$n" -ge 9 ] || { echo "expected >=9 tests, got '$n'"; exit 1; }
# ICD build/exports/T259 present hook still fine
bash orch/accept/T255.sh
echo PASS
