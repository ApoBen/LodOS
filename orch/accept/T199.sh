#!/bin/bash
set -e; set -o pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS
S=scripts/guest-hangover-dxvk.sh
[ -x $S ] || { echo "no script"; exit 1; }
bash -n $S
D=$(ls -d build/hangover/dxvk/dxvk-* 2>/dev/null | head -1); [ -n "$D" ] || { echo "dxvk not extracted"; exit 1; }
F=$(find "$D" -name d3d11.dll | head -1); [ -n "$F" ] || { echo "no d3d11.dll"; exit 1; }
objdump -f "$F" | grep -qi 'pe-\|pei-' || { echo "d3d11.dll not PE"; exit 1; }
O=$(DRY_RUN=1 DXVK_DIR="$D" bash $S /tmp/t199-prefix 2>&1) || { echo "$O" | tail; echo "dry run failed"; exit 1; }
for d in d3d9 d3d11 dxgi; do grep -q "$d" <<<"$O" || { echo "dry run lacks $d"; exit 1; }; done
grep -q 'system32' <<<"$O" && grep -q 'DllOverrides' <<<"$O" || { echo "dry run lacks system32/overrides"; exit 1; }
[ ! -e /tmp/t199-prefix ] || { echo "DRY_RUN touched prefix"; exit 1; }
grep -q '^## DXVK (T199)' docs/research/S4-wine-prebuilt.md || { echo "no doc section"; exit 1; }
sed -n '/^## DXVK (T199)/,/^## /p' docs/research/S4-wine-prebuilt.md | grep -qiE 'x86-64|x86_64|i386|arm64' || { echo "doc lacks PE machine"; exit 1; }
echo PASS
