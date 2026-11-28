#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
git diff --quiet HEAD -- tools/glesprobe/glesprobe.c || { echo "probe edited"; exit 1; }
O=$(timeout 15m bash scripts/pc-glesprobe-guest.sh 2>&1) || { echo "$O" | tail -30; echo "script rc!=0"; exit 1; }
grep -E '^(BATCH|NOBATCH) ' <<<"$O" | tail -20
red() { grep -qE "^$1 CASE $2 center=(2[0-5][0-9]|1[5-9][0-9]),[0-3]?[0-9],[0-3]?[0-9],255 " <<<"$O"; }
for m in BATCH NOBATCH; do
  grep -qiE "^$m RENDERER .*zink" <<<"$O" || { echo "$m: no zink"; exit 1; }
  red $m solid_shader || { echo "$m solid_shader not red"; exit 1; }
  red $m rgba_linear || { echo "$m rgba_linear not red"; exit 1; }
  # probe bytes (B0,G0,R255) as GL_BGRA_EXT -> spec-correct sample is RED (review63)
  for c in bgra_linear bgra_rowlength bgra_subimage rgbx_shader; do red $m $c || { echo "$m $c not red"; exit 1; }; done
done
grep -q '^## T142 fix' docs/research/T097-zink-texture.md || { echo "doc section missing"; exit 1; }
! pgrep -f 'build/pc-guest-gpu/vkb_serve[r]' >/dev/null || { echo "vkb_server left running"; exit 1; }
# regress: bridge zink triangle still ok
bash orch/accept/T118.sh >/tmp/T142.t118.log 2>&1 || { tail -15 /tmp/T142.t118.log; echo "T118 regress"; exit 1; }
echo PASS
