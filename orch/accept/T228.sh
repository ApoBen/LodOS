#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
H=native/vk-bridge/icd/ahb_wsi_proto.h; T=native/vk-bridge/tests/test_ahb_wsi_proto.c; [ -f $H ] && [ -f $T ] || { echo missing; exit 1; }
S=""; [ -f native/vk-bridge/icd/ahb_wsi_proto.c ] && S=native/vk-bridge/icd/ahb_wsi_proto.c
W=$(mktemp -d); trap 'rm -rf $W' EXIT
cc -std=c11 -Wall -Wextra -Werror -D_GNU_SOURCE -Inative/vk-bridge/icd $T $S -o $W/t
O=$($W/t); echo "$O" | tail -2; grep -qE 'AHB_WSI_PROTO_TESTS OK [0-9]+' <<<"$O" || exit 1
n=$(grep -oE 'OK [0-9]+' <<<"$O" | awk '{print $2}'); [ $n -ge 6 ] || { echo "tests $n"; exit 1; }
grep -q SCM_RIGHTS $H$( [ -n "$S" ] && echo " $S") 2>/dev/null || grep -q SCM_RIGHTS $H $S || { echo "no scm"; exit 1; }
grep -q ahb_wsi_proto scripts/selftest.sh || { echo selftest; exit 1; }
git diff --quiet HEAD -- native/vk-bridge/icd/wsi_wayland.c || true
echo PASS
