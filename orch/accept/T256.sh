#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
D=native/vk-bridge/icd; T=native/vk-bridge/tests/test_wsi_ahb_swap.c
grep -q 'wsi_ahb_swap_write' $D/wsi_ahb_swap.h || { echo "no write decl"; exit 1; }
grep -q 'mmap(' $D/wsi_ahb_swap.c || { echo "write does not mmap"; exit 1; }
grep -q 'munmap(' $D/wsi_ahb_swap.c || { echo "no munmap"; exit 1; }
grep -q 'wsi_ahb_swap_write' $T || { echo "tests never call write"; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT
cc -std=c11 -Wall -Wextra -Werror -D_GNU_SOURCE -pthread -I$D $T $D/wsi_ahb_swap.c $D/ahb_wsi_select.c $D/ahb_wsi_client.c $D/ahb_wsi_proto.c -o $W/t
O=$(timeout 60 $W/t 2>&1); echo "$O" | tail -10
grep -q 'WSI_AHB_SWAP_TESTS OK 8' <<<"$O" || { echo "need 8 tests"; exit 1; }
grep -qx 'WRITE_ROUNDTRIP ok bytes=8192' <<<"$O" || { echo "roundtrip missing"; exit 1; }
grep -qx 'WRITE_GUARDS ok' <<<"$O" || { echo "guards missing"; exit 1; }
for k in 'ACQ_AFTER_RELEASE idx=' 'ACQ_TIMEOUT ms=' 'NOTSUP_OK' 'LODOS_WSI_PATH=zero_copy slots=3 64x32' 'reason=alloc_failed' 'reason=no_env'; do grep -q "$k" <<<"$O" || { echo "regressed: $k"; exit 1; }; done
echo PASS
