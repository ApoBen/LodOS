#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
D=native/vk-bridge/icd; T=native/vk-bridge/tests/test_ahb_wsi_select.c
for f in $D/ahb_wsi_select.c $D/ahb_wsi_select.h $T; do [ -f $f ] || { echo "no $f"; exit 1; }; done
W=$(mktemp -d); trap 'rm -rf $W' EXIT
cc -std=c11 -Wall -Wextra -Werror -D_GNU_SOURCE -pthread -I$D $T $D/ahb_wsi_select.c $D/ahb_wsi_client.c $D/ahb_wsi_proto.c -o $W/t
O=$(LODOS_AHB_WSI_SOCK= timeout 60 $W/t 2>&1); echo "$O" | tail -3
n=$(grep -oE 'AHB_WSI_SELECT_TESTS OK [0-9]+' <<<"$O" | awk '{print $3}'); [ "${n:-0}" -ge 4 ] || exit 1
for r in disabled no_env connect_failed 'reason=ok'; do grep -q "$r" <<<"$O" || { echo "reason $r not exercised"; exit 1; }; done
grep -q ahb_wsi_select scripts/selftest.sh || { echo selftest; exit 1; }
echo PASS
