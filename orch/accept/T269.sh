#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
D=native/vk-bridge/icd; T=native/vk-bridge/tests/test_wsi_ahb_swap.c
B=$(awk '/^void wsi_ahb_swap_destroy\(/{f=1} f{print} f&&/^}/{exit}' $D/wsi_ahb_swap.c)
grep -qE 'DONTWAIT|drain' <<<"$B" || { echo "destroy does not drain"; exit 1; }
grep -q 'test_destroy_drains_release' $T || { echo "no test"; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT
for i in 1 2 3; do
cc -std=c11 -Wall -Wextra -Werror -D_GNU_SOURCE -pthread -I$D $T $D/wsi_ahb_swap.c $D/ahb_wsi_select.c $D/ahb_wsi_client.c $D/ahb_wsi_proto.c -o $W/t
O=$(timeout 60 $W/t 2>&1) || { echo "$O" | tail; exit 1; }
grep -q 'DESTROY_DRAIN ok' <<<"$O" || { echo "no DESTROY_DRAIN ok (run $i)"; exit 1; }
n=$(grep -oE 'WSI_AHB_SWAP_TESTS OK [0-9]+' <<<"$O" | awk '{print $3}'); [ "${n:-0}" -ge 13 ] || { echo "tests=$n <13"; exit 1; }
done
bash orch/accept/T263.sh >/dev/null || { echo "T263 regressed"; exit 1; }
echo PASS
