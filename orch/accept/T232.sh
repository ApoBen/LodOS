#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C.UTF-8; cd "$(git rev-parse --show-toplevel)"
ctest(){ local o r; o=$(cd native/lodos-wl && timeout 1500 cargo test --locked "$1" 2>&1); echo "$o" | grep -E "test result|^error" | head -3; echo "$o" | grep -q FAILED && return 1; r=$(echo "$o" | grep -oE "test result: ok\. [0-9]+ passed" | awk "{s+=\$4} END{print s+0}"); [ "$r" -ge "$2" ] || { echo "tests $r < $2"; return 1; }; }
paths(){ local bad=0 p; for p in $(grep -ohE "\`[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+\`" "$@" | tr -d "\`" | sort -u); do [ -e "$p" ] || { echo "missing path $p"; bad=1; }; done; return $bad; }
secs(){ local f=$1 h; shift; for h in "$@"; do grep -q "^## $h" $f || { echo "no section $h in $f"; return 1; }; done; }
S="native/vk-bridge/icd/ahb_wsi_client.c native/vk-bridge/icd/ahb_wsi_proto.c"; T=native/vk-bridge/tests/test_ahb_wsi_client.c
for f in $S native/vk-bridge/icd/ahb_wsi_client.h $T; do [ -f $f ] || { echo "no $f"; exit 1; }; done
W=$(mktemp -d); trap 'rm -rf $W' EXIT
cc -std=c11 -Wall -Wextra -Werror -D_GNU_SOURCE -pthread -Inative/vk-bridge/icd $T $S -o $W/t
O=$(timeout 60 $W/t 2>&1); echo "$O" | tail -2; n=$(grep -oE 'AHB_WSI_CLIENT_TESTS OK [0-9]+' <<<"$O" | awk '{print $4}'); [ "${n:-0}" -ge 4 ] || exit 1
grep -q ahb_wsi_client scripts/selftest.sh || { echo selftest; exit 1; }
echo PASS
