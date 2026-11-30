#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
D=native/vk-bridge/icd; T=native/vk-bridge/tests/test_wsi_ahb_swap.c
grep -q 'wsi_ahb_swap_present' $D/wsi_ahb_swap.h || { echo "no present decl"; exit 1; }
grep -q 'wsi_ahb_swap_acquire' $D/wsi_ahb_swap.h || { echo "no acquire decl"; exit 1; }
grep -q 'ahb_wsi_client_wait_release' $D/wsi_ahb_swap.c || { echo "acquire never waits"; exit 1; }
grep -q 'ahb_wsi_client_present' $D/wsi_ahb_swap.c || { echo "no present call"; exit 1; }
grep -q 'accept(' $T || { echo "mock never accepts"; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT
cc -std=c11 -Wall -Wextra -Werror -D_GNU_SOURCE -pthread -I$D $T $D/wsi_ahb_swap.c $D/ahb_wsi_select.c $D/ahb_wsi_client.c $D/ahb_wsi_proto.c -o $W/t
O=$(timeout 60 $W/t 2>&1); echo "$O" | tail -8
grep -q 'WSI_AHB_SWAP_TESTS OK 6' <<<"$O" || { echo "need 6 tests"; exit 1; }
grep -qE 'ACQ_AFTER_RELEASE idx=[0-2]$' <<<"$O" || { echo "release cycle not exercised"; exit 1; }
ms=$(grep -oE 'ACQ_TIMEOUT ms=[0-9]+' <<<"$O" | grep -oE '[0-9]+$'); [ -n "$ms" ] && [ "$ms" -ge 150 ] && [ "$ms" -le 1500 ] || { echo "timeout ms=$ms bad"; exit 1; }
grep -q 'NOTSUP_OK' <<<"$O" || { echo "notsup not exercised"; exit 1; }
# earlier T253 cases still present
for k in 'LODOS_WSI_PATH=zero_copy slots=3 64x32' 'reason=alloc_failed' 'reason=no_env'; do grep -q "$k" <<<"$O" || { echo "regressed: $k"; exit 1; }; done
echo PASS
