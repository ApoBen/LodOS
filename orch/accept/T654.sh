#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: FOLLOWS_ANDROID_THEME=1 KICAD_FULL_WINDOW=1 SHOTS=1' orch/tasks/T654.md || { echo "no RESULT"; exit 1; }
for f in docs/screens/T654-kicad.png docs/screens/T654-bazaar-dark.png docs/screens/T654-bazaar-light.png; do [ -s "$f" ] || { echo "missing $f"; exit 1; }; done
# dark check: mean luminance of both shots must be low
python3 -I - <<'PY' || exit 1
from PIL import Image, ImageStat
lum=lambda f: ImageStat.Stat(Image.open(f).convert("L")).mean[0]
d,l=lum("docs/screens/T654-bazaar-dark.png"),lum("docs/screens/T654-bazaar-light.png"); print(d,l); assert d<110 and l>140, "theme does not follow"
w,h=Image.open("docs/screens/T654-kicad.png").size; assert w>h, "kicad not landscape"
PY
echo PASS
