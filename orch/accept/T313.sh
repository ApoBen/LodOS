#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
[ -f scripts/phone-bench.sh ] || { echo "no script"; exit 1; }
O=$(timeout 60m bash scripts/phone-bench.sh 2>&1) || { tail -60 <<<"$O"; echo "bench rc!=0"; exit 1; }
tail -10 <<<"$O"
for k in GLMARK2 VKMARK; do v=$(grep -oP "^$k=\K[0-9.]+" <<<"$O"); python3 -c "assert float('${v:-0}')>0" || { echo "$k missing"; exit 1; }; done
grep -qiE '^RENDERER=.*(llvmpipe|softpipe|swiftshader)' <<<"$O" && { echo "software renderer"; exit 1; }
grep -qiE '^VKDEV=.*(mali|panvk)' <<<"$O" || { echo "vk device not Mali"; exit 1; }
D=docs/research/PARITY-phone.md; [ -f $D ] || { echo "no doc"; exit 1; }
grep -q 'Winlator' $D && grep -q 'GameHub' $D && grep -q 'Kullanıcı için' $D && grep -q 'LodOS Windows path' $D || { echo "doc sections missing"; exit 1; }
echo PASS
