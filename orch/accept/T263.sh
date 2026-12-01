#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
D=native/vk-bridge/icd; WS=$(ls $D/wsi_w*.c | grep -v ahb)
grep -q 'int wsi_ahb_wait_fence(int fd, int timeout_ms)' $D/wsi_ahb_swap.h || { echo "no prototype"; exit 1; }
grep -q 'POLLIN' $D/wsi_ahb_swap.c || { echo "helper not poll-based"; exit 1; }
B=$(awk '/^static VkResult wsi_present_one\(/{f=1} f{print} f&&/^}/{exit}' $WS)
grep -qE 'wsi_ahb_wait_fence\(rel, *[0-9]+\)' <<<"$B" || { echo "present does not wait release fence"; exit 1; }
w=$(grep -n 'wsi_ahb_wait_fence' <<<"$B" | head -1 | cut -d: -f1); x=$(grep -n 'wsi_ahb_swap_write' <<<"$B" | head -1 | cut -d: -f1)
[ "$w" -lt "$x" ] || { echo "wait must precede write"; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT
cc -std=c11 -Wall -Wextra -Werror -D_GNU_SOURCE -pthread -I$D native/vk-bridge/tests/test_wsi_ahb_swap.c $D/wsi_ahb_swap.c $D/ahb_wsi_select.c $D/ahb_wsi_client.c $D/ahb_wsi_proto.c -o $W/t
O=$(timeout 60 $W/t 2>&1) || { echo "$O" | tail; exit 1; }
grep -q 'WAIT_FENCE ok' <<<"$O" || { echo "no WAIT_FENCE ok"; exit 1; }
n=$(grep -oE 'WSI_AHB_SWAP_TESTS OK [0-9]+' <<<"$O" | awk '{print $3}'); [ "${n:-0}" -ge 12 ] || { echo "tests=$n <12"; exit 1; }
bash orch/accept/T259.sh
