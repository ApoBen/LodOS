#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
! grep -q productFlavors android/app/build.gradle.kts || { echo 'flavors re-added (D50)'; exit 1; }
O=$(ZC_CLIENT=glmark2 timeout 50m bash scripts/phone-app-zc.sh 2>&1) || { tail -60 <<<"$O"; echo "rc!=0"; exit 1; }
tail -12 <<<"$O"
grep -q '^CRASH=0' <<<"$O" || { echo crash; exit 1; }
! grep -qiE 'could not create swapchain|MESA_VK_WSI_DEBUG=sw|llvmpipe' build/t389/glmark.log || { grep -iE 'swapchain|llvmpipe' build/t389/glmark.log | head -5; echo "no real swapchain"; exit 1; }
z=$(grep -oP '^APP_ZC_DMABUF=\K[0-9]+' <<<"$O" | tail -1); m=$(grep -oP '^APP_SHM_COPY=\K[0-9]+' <<<"$O" | tail -1)
python3 -c "z,m=int('${z:-0}'),int('${m:-1}');print('dmabuf',z,'shm',m);assert z>=300 and m==0"
sec=$(awk '/^## T419 app glmark2 swapchain/{f=1;next} f&&/^## /{f=0} f' docs/research/phone-zero-copy.md)
grep -qE 'ROOT_CAUSE=.{20,}' <<<"$sec" || { echo "doc ROOT_CAUSE missing"; exit 1; }
echo PASS
