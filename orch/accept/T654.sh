#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: FLATPAK_DARK=1 KICAD_FULL_WINDOW=1 SHOTS=1' orch/tasks/T654.md || { echo "no RESULT"; exit 1; }
for f in docs/screens/T654-kicad.png docs/screens/T654-bazaar.png; do [ -s "$f" ] || { echo "missing $f"; exit 1; }; done
# dark check: mean luminance of both shots must be low
python3 -I - <<'PY' || exit 1
from PIL import Image, ImageStat
for f in ["docs/screens/T654-kicad.png","docs/screens/T654-bazaar.png"]:
    m=ImageStat.Stat(Image.open(f).convert("L")).mean[0]; print(f, round(m)); assert m<110, f+" not dark"
w,h=Image.open("docs/screens/T654-kicad.png").size; assert w>h, "kicad not landscape"
PY
echo PASS
