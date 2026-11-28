#!/bin/bash
set -e; set -o pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS
T=tools/pe-chpe.py; S=scripts/guest-hangover-dxvk.sh
[ -f $T ] || { echo "no $T"; exit 1; }
grep -qE '^import|^from' $T; ! grep -qE '^(import|from) +pefile' $T || { echo "pefile not allowed"; exit 1; }
D=$(ls -d build/hangover/dxvk/dxvk-* 2>/dev/null | head -1); [ -n "$D" ] || { echo "dxvk not extracted"; exit 1; }
X=$(python3 -I $T "$D/x64/d3d11.dll"); echo "$X"
grep -q 'arm64ec=no' <<<"$X" || { echo "x64 must be arm64ec=no"; exit 1; }
if [ -d "$D/arm64ec" ]; then
  A=$(python3 -I $T "$D/arm64ec/d3d11.dll"); echo "$A"
  grep -qE 'arm64ec=(yes|no)' <<<"$A" || { echo "bad output"; exit 1; }
  if grep -q 'arm64ec=yes' <<<"$A"; then
    O=$(DRY_RUN=1 DXVK_DIR="$D" bash $S /tmp/t200-prefix 2>&1)
    grep -q 'arm64ec/' <<<"$O" || { echo "default should use arm64ec/"; exit 1; }
  fi
fi
O=$(DRY_RUN=1 DXVK_ARCH=x64 DXVK_DIR="$D" bash $S /tmp/t200-prefix 2>&1)
grep -q 'x64/' <<<"$O" && ! grep -q 'arm64ec/' <<<"$O" || { echo "DXVK_ARCH=x64 broken"; exit 1; }
grep -q 'syswow64' <<<"$O" || { echo "syswow64 missing"; exit 1; }
[ ! -e /tmp/t200-prefix ] || { echo "DRY_RUN touched prefix"; exit 1; }
sed -n '/^## DXVK ARM64EC (T200)/,/^## /p' docs/research/S4-wine-prebuilt.md | grep -q 'chpe=' || { echo "doc lacks tool output"; exit 1; }
echo PASS
