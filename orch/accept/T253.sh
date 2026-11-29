#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
D=native/vk-bridge/icd; T=native/vk-bridge/tests/test_wsi_ahb_swap.c
for f in $D/wsi_ahb_swap.c $D/wsi_ahb_swap.h $T; do [ -f $f ] || { echo "no $f"; exit 1; }; done
grep -q 'ahb_wsi_client_alloc_slots' $D/wsi_ahb_swap.c || { echo "no alloc call"; exit 1; }
grep -q 'accept(' $T || { echo "mock never accepts"; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT
cc -std=c11 -Wall -Wextra -Werror -D_GNU_SOURCE -pthread -I$D $T $D/wsi_ahb_swap.c $D/ahb_wsi_select.c $D/ahb_wsi_client.c $D/ahb_wsi_proto.c -o $W/t
O=$(timeout 60 $W/t 2>&1); echo "$O" | tail -5
grep -q 'WSI_AHB_SWAP_TESTS OK 3' <<<"$O" || exit 1
grep -q 'LODOS_WSI_PATH=zero_copy slots=3 64x32' <<<"$O" || { echo "ok path not exercised"; exit 1; }
grep -q 'reason=alloc_failed' <<<"$O" || { echo "alloc_failed not exercised"; exit 1; }
grep -q 'reason=no_env' <<<"$O" || { echo "no_env not exercised"; exit 1; }
grep -q 'wsi_ahb_swap' scripts/selftest.sh || { echo selftest; exit 1; }
echo PASS
