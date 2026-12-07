#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
S=$(sed -n '/^## Wine on phone T409/,/^## [^W]/p' docs/research/gamenative-reuse.md)
grep -qE 'WINE_VER=[0-9a-zA-Z]' <<<"$S" || { echo "no wine version"; exit 1; }
grep -q 'WINE_WINDOW=1' <<<"$S" || { echo "no window"; exit 1; }
[ -x scripts/phone-wine.sh ] || { echo "no script"; exit 1; }
P=docs/screens/T409-wine.png; [ -s $P ] || { echo "no png"; exit 1; }
python3 - $P <<'PY'
import sys; from PIL import Image, ImageStat
s=ImageStat.Stat(Image.open(sys.argv[1]).convert('L')); print(f"mean {s.mean[0]:.1f} sd {s.stddev[0]:.1f}")
assert s.mean[0]>15 and s.stddev[0]>8
PY
echo PASS
