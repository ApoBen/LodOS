#!/bin/bash
set -eo pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
W=scripts/phone-wine.sh; H=scripts/hades.sh
bash -n $W && bash -n $H || { echo "syntax"; exit 1; }
[ -x $H ] || { echo "hades.sh not executable"; exit 1; }
grep -q -- '-extension MIT-SHM' $W || { echo "no -extension MIT-SHM"; exit 1; }
grep -q 'MESA_VK_WSI_DEBUG=sw' $W || { echo "no sw WSI env"; exit 1; }
grep -q 'explicit_layer.d' $W || { echo "no VK_LAYER_PATH"; exit 1; }
grep -q -- '--exe' $W || { echo "no --exe"; exit 1; }
grep -q 'winecfg' $W || { echo "winecfg default removed"; exit 1; }
grep -q 'x64Vk/Hades.exe' $H && grep -q -- '--game-mode' $H && grep -q 'phone-wine.sh' $H || { echo "hades.sh wrong"; exit 1; }
grep -q '## Path C wiring (T425)' docs/research/gamenative-reuse.md || { echo "no doc"; exit 1; }
echo PASS
