#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
D=/tmp/T105-dest; rm -rf $D build/lodos-fg-inst
cmake -S native/lodos-fg -B build/lodos-fg-inst -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr >/tmp/T105.cmake.log 2>&1 || { tail -20 /tmp/T105.cmake.log; exit 1; }
cmake --build build/lodos-fg-inst -j8 >/tmp/T105.build.log 2>&1 || { tail -20 /tmp/T105.build.log; exit 1; }
DESTDIR=$D cmake --install build/lodos-fg-inst >/tmp/T105.inst.log 2>&1 || { tail -20 /tmp/T105.inst.log; exit 1; }
so=$(find $D -name '*.so' | head -1); test -n "$so"
j=$(find $D/usr/share/vulkan/explicit_layer.d -name '*.json' | head -1); test -n "$j"
python3 -I - "$j" "${so#$D}" <<'PY'
import json,sys
m=json.load(open(sys.argv[1])); lp=m['layer']['library_path']
assert m['layer']['name']=='VK_LAYER_LODOS_fg', m['layer']['name']
assert lp==sys.argv[2], (lp, sys.argv[2])
PY
R=native/lodos-fg/README.md
for s in '## Build' '## Install' '## Usage' '## Environment variables' '## License'; do grep -qF "$s" $R || { echo "README missing $s"; exit 1; }; done
for v in $(grep -oE 'getenv\("LODOS_FG[A-Z_]*"' native/lodos-fg/src/layer.c | grep -oE 'LODOS_FG[A-Z_]*' | sort -u); do grep -q "$v" $R || { echo "README missing $v"; exit 1; }; done
echo PASS
