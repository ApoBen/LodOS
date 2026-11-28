#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
grep -q 'VKB_TRACE' native/vk-bridge/server/vkb_server.c || { echo "no VKB_TRACE"; exit 1; }
grep -q 'VKB_TRACE' scripts/pc-glesprobe-guest.sh || { echo "script not passing VKB_TRACE"; exit 1; }
grep -q '^## T146 trace' docs/research/T097-zink-texture.md || { echo "doc section missing"; exit 1; }
T=/mnt/SSD/LodOS/build/T146-vkb-trace.log; rm -f "$T"
O=$(VKB_TRACE=$T timeout 15m bash scripts/pc-glesprobe-guest.sh 2>&1) || { echo "$O" | tail -30; echo "script rc!=0"; exit 1; }
grep -E '^(BATCH|NOBATCH) CASE' <<<"$O" | tail -12
[ -s "$T" ] || { echo "trace empty"; exit 1; }
echo "== trace lines: $(wc -l <"$T")"
echo "== EXT"; grep -E '^EXT ' "$T" | sort -u | head -80
echo "== command histogram"; awk '{print $1}' "$T" | sort | uniq -c | sort -rn | head -40
echo "== upload detail"; grep -E 'CopyBufferToImage|CopyMemoryToImage|TransitionImageLayout|SRCSUM' "$T" | head -40
grep -qE 'vkQueueSubmit' "$T" || { echo "no submit traced"; exit 1; }
grep -qE 'vkCreateImage' "$T" || { echo "no image traced"; exit 1; }
grep -qE 'CopyBufferToImage|CopyMemoryToImage' "$T" || echo "WARN: no buffer->image copy seen (zink may upload via mapped LINEAR image or host_image_copy)"
! pgrep -f 'build/pc-guest-gpu/vkb_serve[r]' >/dev/null || { echo "vkb_server left running"; exit 1; }
bash orch/accept/T118.sh >/tmp/T146.t118.log 2>&1 || { tail -15 /tmp/T146.t118.log; echo "T118 regress"; exit 1; }
echo PASS
