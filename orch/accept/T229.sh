#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
D=tests/fixtures/ahb-wsi; n=$(ls $D/*.hex 2>/dev/null | grep -vc invalid); i=$(ls $D/invalid-*.hex 2>/dev/null | wc -l)
[ $n -ge 6 ] && [ $i -ge 3 ] || { echo "fixtures valid=$n invalid=$i"; exit 1; }
grep -q 'ahb-wsi' native/lodos-wl/src/ahb_proto.rs && grep -q 'ahb-wsi' native/vk-bridge/tests/test_ahb_wsi_proto.c || { echo "fixtures not used"; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT
cc -std=c11 -Wall -Wextra -Werror -D_GNU_SOURCE -Inative/vk-bridge/icd native/vk-bridge/tests/test_ahb_wsi_proto.c native/vk-bridge/icd/ahb_wsi_proto.c -o $W/t
O=$($W/t $D 2>&1 || $W/t 2>&1); echo "$O" | tail -2; grep -qE 'AHB_WSI_PROTO_TESTS OK [0-9]+' <<<"$O" || exit 1
c=$(grep -oE 'OK [0-9]+' <<<"$O" | awk '{print $2}'); [ $c -ge 10 ] || { echo "c tests $c"; exit 1; }
O=$(cd native/lodos-wl && timeout 1200 cargo test --locked ahb_proto 2>&1); echo "$O" | grep -E 'test result: ok\. [1-9]' | head -2
r=$(echo "$O" | grep -oE 'test result: ok\. [0-9]+ passed' | awk '{s+=$4} END{print s+0}'); [ $r -ge 10 ] || { echo "rust tests $r"; exit 1; }
echo "$O" | grep -q FAILED && exit 1
echo PASS
