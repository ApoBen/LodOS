#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
grep -q 'VKB_ICD_TRACE' scripts/pc-glesprobe-guest.sh || { echo "script not passing VKB_ICD_TRACE"; exit 1; }
grep -q '^## T150 push trace' docs/research/T097-zink-texture.md || { echo "doc section missing"; exit 1; }
git diff --quiet HEAD -- tools/glesprobe/glesprobe.c || { echo "probe edited"; exit 1; }
T=/mnt/SSD/LodOS/build/T150-vkb-trace.log; rm -f "$T"
O=$(VKB_TRACE=$T VKB_ICD_TRACE=1 timeout 15m bash scripts/pc-glesprobe-guest.sh 2>&1) || { tail -30 <<<"$O"; echo "script rc!=0"; exit 1; }
grep -E '^(BATCH|NOBATCH) CASE' <<<"$O" | tail -14
echo "== ICD push (guest side)"; grep -E 'VKB_ICD_TRACE (push_write|push_image|vkCmdPushDescriptorSet|UpdateDescriptor|find_template|CreateDescriptorUpdateTemplate)' <<<"$O" | sort | uniq -c | sort -rn | head -40
echo "== server PUSHW (host side)"; grep -E '^PUSHW ' "$T" | sort | uniq -c | sort -rn | head -40
grep -qE 'VKB_ICD_TRACE push_image sampler=[0-9]+ view=[0-9]+' <<<"$O" || { echo "no ICD push_image lines"; exit 1; }
grep -qE '^PUSHW i=[0-9]+ type=[0-9]+ count=[0-9]+ binding=[0-9]+ sampler=0x[0-9a-fA-F]+ view=0x[0-9a-fA-F]+ layout=[0-9]+' "$T" || { echo "no server PUSHW lines with fields"; exit 1; }
! pgrep -f 'build/pc-guest-gpu/vkb_serve[r]' >/dev/null || { echo "vkb_server left running"; exit 1; }
echo PASS
