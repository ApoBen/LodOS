#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
want=$(sha256sum build/panvk-kbase-glibc/libvulkan_panfrost.so | cut -d' ' -f1)
O=$(timeout 50m bash scripts/phone-app-zc.sh 2>&1) || { tail -60 <<<"$O"; echo "rc!=0"; exit 1; }
tail -12 <<<"$O"
got=$(grep -oP '^DRIVER_SHA=\K[0-9a-f]{64}' <<<"$O" | tail -1)
[ "$got" = "$want" ] || { echo "driver sha '$got' != bundled $want"; exit 1; }
grep -q '^CRASH=0' <<<"$O" || { echo crash; exit 1; }
f=$(grep -oP '^FPS_APP=\K[0-9.]+' <<<"$O" | tail -1)
python3 -c "f=float('${f:-0}');print('fps',f);assert f>=5"
grep -iE 'llvmpipe|softpipe|swiftshader' <<<"$O" && { echo "sw renderer"; exit 1; }
s=$(sed -n '/^## T390 app glmark2 crash/,/^## /p' docs/research/phone-zero-copy.md)
grep -qE 'ROOT_CAUSE=.{15,}' <<<"$s" || { echo "doc ROOT_CAUSE missing"; exit 1; }
grep -qiE 'ROOT_CAUSE=.*(unknown|not isolated|unclear)' <<<"$s" && { echo "vague root cause"; exit 1; }
echo PASS
