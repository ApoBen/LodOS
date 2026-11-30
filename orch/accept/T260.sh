#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
F=docs/design/wlr-ahb-target.md
[ -f $F ] || { echo "no $F"; exit 1; }
for s in '## Upstream study' '## Design' '## Patch plan' '## Tasks' '## License'; do grep -qF "$s" $F || { echo "missing $s"; exit 1; }; done
grep -q 'wlroots-android-bridge' $F || { echo "upstream not studied"; exit 1; }
grep -qE '[0-9a-f]{7,40}' $F || { echo "no upstream commit sha"; exit 1; }
grep -q 'LODOS_WLR_AHB' $F || { echo "no env switch"; exit 1; }
grep -q 'wlr_allocator\|wlr_dmabuf_attributes' $F || { echo "no wlroots allocator design"; exit 1; }
[ $(wc -w < $F) -ge 700 ] || { echo "too short"; exit 1; }
echo PASS
