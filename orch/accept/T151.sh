#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
[ -n "${TABLET_SERIAL:-}" ] || { echo "no TABLET_SERIAL"; exit 1; }
O=$(TABLET_SERIAL=$TABLET_SERIAL timeout 30m bash scripts/tablet-guest-zink.sh 2>&1) || { echo "$O" | tail -30; echo "script rc!=0"; exit 1; }
grep -E '^(RENDERER|CASE) ' <<<"$O" || true
grep -qiE '^RENDERER .*zink.*(turnip|adreno|fd)' <<<"$O" || { echo "renderer not zink on Turnip"; echo "$O" | tail -20; exit 1; }
! grep -qiE 'llvmpipe|lavapipe|softpipe|swiftshader' <<<"$O" || { echo "sw renderer"; exit 1; }
r=$(sed -n 's/^CASE rgba_linear center=\([0-9]*\),\([0-9]*\),.*/\1 \2/p' <<<"$O" | head -1)
read -r R G <<<"${r:-0 255}"
[ "$R" -ge 200 ] && [ "$G" -le 60 ] || { echo "rgba_linear not red ($r)"; exit 1; }
grep -q '^CASE solid_shader ' <<<"$O" || { echo "solid_shader missing"; exit 1; }
grep -q '## Guest zink GLES (T151)' docs/research/turnip-tablet.md
echo PASS
