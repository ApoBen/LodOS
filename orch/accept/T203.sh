#!/bin/bash
set -e; set -o pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS
grep -q 'vkd3d' scripts/fetch-hangover.sh || { echo "fetch lacks vkd3d"; exit 1; }
D=$(ls -d build/hangover/vkd3d/vkd3d-proton-*/ 2>/dev/null | head -1); [ -n "$D" ] || { echo "vkd3d not extracted"; exit 1; }
[ -f "$D/x64/d3d12.dll" ] && [ -f "$D/x64/d3d12core.dll" ] || { echo "missing x64 dlls"; exit 1; }
grep -qi 'vkd3d' build/hangover/MANIFEST.txt || { echo "manifest"; exit 1; }
O=$(python3 -I tools/pe-chpe.py "$D/x64/d3d12.dll"); echo "$O"; grep -q 'machine=0x8664' <<<"$O" || { echo "pe-chpe"; exit 1; }
O=$(DRY_RUN=1 VKD3D=1 bash scripts/guest-hangover-dxvk.sh 2>&1) || { echo "$O" | tail -20; echo "dry run rc"; exit 1; }
grep -E '^VKD3D_COPY .*d3d12\.dll' <<<"$O" && grep -qE '^VKD3D_COPY .*d3d12core\.dll' <<<"$O" || { echo "$O" | tail; echo "no VKD3D_COPY lines"; exit 1; }
grep -q '## vkd3d-proton (T203)' docs/research/S4-wine-prebuilt.md && grep -qi 'LGPL' docs/research/S4-wine-prebuilt.md || { echo "doc"; exit 1; }
echo PASS
