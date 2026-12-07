#!/bin/bash
set -eo pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
grep -q -- '--no-mitshm' scripts/pc-gamemode.sh || { echo "no --no-mitshm"; exit 1; }
O=$(timeout 300 bash scripts/pc-gamemode-swwsi.sh 2>&1) || { echo "$O" | tail -20; echo "script fail"; exit 1; }
echo "$O" | tail -15
grep -qE '^RC=0$' <<<"$O" || { echo "vkcube rc"; exit 1; }
D=$(grep -m1 '^DEVICE=' <<<"$O"); grep -qiE 'llvmpipe|lavapipe|swiftshader|^DEVICE=$' <<<"$D" && { echo "sw device: $D"; exit 1; }
E=$(grep -m1 '^EXT=' <<<"$O"); grep -q 'DRI3' <<<"$E" && { echo "DRI3 present"; exit 1; }; grep -q 'MIT-SHM' <<<"$E" && { echo "MIT-SHM still on"; exit 1; }
python3 -c "import sys;f=float(sys.argv[1]);assert f>=10,f" "$(grep -m1 '^FPS=' <<<"$O" | cut -d= -f2)" || { echo "fps"; exit 1; }
[ -s docs/screens/T423-swwsi.png ] || { echo "no png"; exit 1; }
S=$(sed -n '/## SW WSI on no-DRI3 X (T423)/,$p' docs/research/gamenative-vulkan.md)
for k in 'DEVICE=.+' 'FPS=[0-9]' 'EXT=.+' 'RENDERS_ON_GPU=(yes|no)'; do grep -qE "$k" <<<"$S" || { echo "doc missing $k"; exit 1; }; done
echo PASS
