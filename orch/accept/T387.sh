#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
bash scripts/check-patches.sh >/dev/null || { echo "check-patches failed"; exit 1; }
O=$(timeout 40m bash scripts/phone-gpu-client.sh 2>&1) || { tail -60 <<<"$O"; echo "rc!=0"; exit 1; }
tail -10 <<<"$O"
grep -q '^CRASH=0' <<<"$O" || { echo crash; exit 1; }
grep -q '^DMABUF=1' <<<"$O" || { echo "client did not use linux-dmabuf"; exit 1; }
grep -qiE '^CLIENT_RENDERER=.*(llvmpipe|softpipe|swiftshader)' <<<"$O" && { echo "client on software"; exit 1; }
g=$(grep -oP '^FPS_GPU=\K[0-9.]+' <<<"$O"); s=$(grep -oP '^FPS_SW=\K[0-9.]+' <<<"$O")
python3 -c "g,s=float('${g:-0}'),float('${s:-0}');print(f'GPU {g} SW {s}');assert g>=30 and s>0, 'FPS_GPU<30'"
sed -n '/^## T387 zero-copy perf/,/^## /p' docs/research/phone-zero-copy.md | grep -q 'DRIVER_SHA_MATCH=yes' || { echo "doc section/SHA line missing"; exit 1; }
echo PASS
