#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
O=$(timeout 15m bash scripts/pc-glesprobe-guest.sh 2>&1) || { echo "$O" | tail -30; echo "script rc!=0"; exit 1; }
echo "$O" | grep -E '^(BATCH|NOBATCH) ' | tail -20
for m in BATCH NOBATCH; do
  grep -qiE "^$m RENDERER .*zink.*(Arc|lodos|Intel)" <<<"$O" || { echo "$m: no zink renderer line"; exit 1; }
  for c in rgba_linear bgra_linear bgra_rowlength bgra_subimage rgbx_shader; do
    grep -q "^$m CASE $c center=" <<<"$O" || { echo "$m missing case $c"; exit 1; }
  done
done
grep -q '^## Via bridge (T139)' docs/research/T097-zink-texture.md
grep -q 'NOBATCH CASE' docs/research/T097-zink-texture.md || { echo "doc lacks raw lines"; exit 1; }
! pgrep -f 'build/pc-guest-gpu/vkb_server' >/dev/null || { echo "vkb_server left running"; exit 1; }
echo PASS
