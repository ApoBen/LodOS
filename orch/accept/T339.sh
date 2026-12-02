#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(GPU_CLIENT_ENV="MESA_VK_WSI_DEBUG=sw" timeout 40m bash scripts/phone-gpu-client.sh 2>&1) || { tail -60 <<<"$O"; echo "rc!=0"; exit 1; }
tail -12 <<<"$O"
grep -q '^CRASH=0' <<<"$O" || { echo crash; exit 1; }
grep -q '^WSI=' <<<"$O" || { echo "no WSI line"; exit 1; }
grep -qiE '^CLIENT_RENDERER=.*(llvmpipe|softpipe|swiftshader|unknown)' <<<"$O" && { echo "client not on GPU"; exit 1; }
grep -qiE '^CLIENT_RENDERER=.*(zink|panvk|mali)' <<<"$O" || { echo "client not GPU"; exit 1; }
g=$(grep -oP '^FPS_GPU=\K[0-9.]+' <<<"$O"); s=$(grep -oP '^FPS_SW=\K[0-9.]+' <<<"$O")
python3 -c "g,s=float('${g:-0}'),float('${s:-0}');assert s>0 and g>=2*s,(g,s);print(f'GPU {g} SW {s}')"
grep -q 'Plan B sw-WSI' docs/research/phone-zero-copy.md || { echo "doc section missing"; exit 1; }
grep -rqs 'MESA_VK_WSI_DEBUG' scripts/phone-desktop.sh scripts/phone-phosh-session.sh android/app/src/main 2>/dev/null || { echo "session not wired"; exit 1; }
echo PASS
