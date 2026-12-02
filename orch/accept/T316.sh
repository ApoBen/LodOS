#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
ls patches/wlroots/0004-*.patch >/dev/null 2>&1 || { echo "no patch 0004"; exit 1; }
grep -q 0004 scripts/phone-wlroots-build.sh || { echo "build lacks 0004"; exit 1; }
O=$(timeout 40m bash scripts/phone-gpu-client.sh 2>&1) || { tail -60 <<<"$O"; echo "rc!=0"; exit 1; }
tail -10 <<<"$O"
grep -q '^CRASH=0' <<<"$O" || { echo crash; exit 1; }
grep -q '^DMABUF=1' <<<"$O" || { echo "client did not use linux-dmabuf"; exit 1; }
grep -qiE '^CLIENT_RENDERER=.*(llvmpipe|softpipe|swiftshader)' <<<"$O" && { echo "client on software"; exit 1; }
grep -qiE '^CLIENT_RENDERER=.*(zink|panvk|mali)' <<<"$O" || { echo "client not GPU"; exit 1; }
g=$(grep -oP '^FPS_GPU=\K[0-9.]+' <<<"$O"); s=$(grep -oP '^FPS_SW=\K[0-9.]+' <<<"$O")
python3 -c "g,s=float('${g:-0}'),float('${s:-0}');assert g>0 and s>0;print(f'GPU {g} SW {s}')"
P=docs/screens/T316-gpu-client.png; [ -f $P ] && [ $(( $(date +%s) - $(stat -c %Y $P) )) -lt 7200 ] || { echo "$P missing/stale"; exit 1; }
grep -q 'GPU clients' docs/research/phone-zero-copy.md || { echo "doc section missing"; exit 1; }
echo PASS
