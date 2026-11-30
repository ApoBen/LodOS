#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
grep -q 'WSI_AHB' native/vk-bridge/test/host_wsi.sh || { echo "no WSI_AHB mode"; exit 1; }
cd native/vk-bridge; source ../../orch/env.sh
O=$(WSI_AHB=1 WSI_FRAMES=60 timeout 20m bash test/host_wsi.sh 2>&1) || { echo "$O" | tail -30; exit 1; }
echo "$O" | tail -6
L=$(grep -oE 'VKB wsi ahb mirror ok sums=[0-9]+ distinct=[0-9]+' <<<"$O" | tail -1)
[ -n "$L" ] || { echo "no mirror ok line"; exit 1; }
n=$(sed -E 's/.*sums=([0-9]+).*/\1/' <<<"$L"); d=$(sed -E 's/.*distinct=([0-9]+)/\1/' <<<"$L")
[ "$n" -ge 30 ] && [ "$d" -ge 2 ] || { echo "too few sums n=$n d=$d"; exit 1; }
grep -qE 'VKB wsi ok frames=([3-9][0-9]|[0-9]{3,})' <<<"$O" || { echo "shm path regressed in ahb mode"; exit 1; }
grep -qiE 'llvmpipe|swiftshader|lavapipe' <<<"$O" && { echo "software renderer used"; exit 1; }
O2=$(timeout 20m bash test/host_wsi.sh 2>&1) || { echo "$O2" | tail -20; exit 1; }
grep -qE 'VKB wsi ok frames=([3-9][0-9]|[0-9]{3,})' <<<"$O2" || { echo "default mode regressed"; exit 1; }
grep -q 'ahb mirror ok' <<<"$O2" && { echo "default mode must not run ahb check"; exit 1; }
echo PASS
