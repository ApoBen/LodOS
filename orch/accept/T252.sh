#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
D=native/vk-bridge/icd; T=native/vk-bridge/tests/test_ahb_wsi_select.c
grep -q 'poll(' $D/ahb_wsi_client.c || { echo "no poll in client"; exit 1; }
grep -q 'LODOS_AHB_HELLO_TIMEOUT_MS' $D/ahb_wsi_client.c || { echo "no timeout env"; exit 1; }
grep -q 'test_hello_timeout' $T || { echo "no timeout test"; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT
cc -std=c11 -Wall -Wextra -Werror -D_GNU_SOURCE -pthread -I$D $T $D/ahb_wsi_select.c $D/ahb_wsi_client.c $D/ahb_wsi_proto.c -o $W/t
s=$(date +%s%N); O=$(LODOS_AHB_WSI_SOCK= timeout 30 $W/t 2>&1); e=$(( ($(date +%s%N)-s)/1000000 )); echo "$O" | tail -4; echo "elapsed_ms=$e"
n=$(grep -oE 'AHB_WSI_SELECT_TESTS OK [0-9]+' <<<"$O" | awk '{print $3}'); [ "${n:-0}" -ge 5 ] || exit 1
grep -q 'reason=hello_failed' <<<"$O" || { echo "hello_failed not exercised"; exit 1; }
grep -q 'reason=ok' <<<"$O" || { echo "ok path regressed"; exit 1; }
# client tests must still pass
cc -std=c11 -Wall -Wextra -Werror -D_GNU_SOURCE -pthread -I$D native/vk-bridge/tests/test_ahb_wsi_client.c $D/ahb_wsi_client.c $D/ahb_wsi_proto.c -o $W/c
timeout 30 $W/c >/dev/null 2>&1 || { echo "client tests regressed"; exit 1; }
echo PASS
