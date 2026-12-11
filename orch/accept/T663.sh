#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: PORTAL_COLOR_SCHEME=1 GTK3_DARK=1' orch/tasks/T663.md || { echo "no RESULT"; exit 1; }
[ -s docs/screens/T663-gtk3-dark.png ] || exit 1
python3 -I -c "from PIL import Image,ImageStat; m=ImageStat.Stat(Image.open('docs/screens/T663-gtk3-dark.png').convert('L')).mean[0]; print(m); assert m<110"
