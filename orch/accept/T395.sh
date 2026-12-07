#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=$(sed -n '/^## Nautilus black T395/,/^## [^N]/p' docs/research/phone-zero-copy.md)
[ -n "$S" ] || { echo "no section"; exit 1; }
grep -qE 'ROOT_CAUSE=.{10,}' <<<"$S" || { echo "no root cause"; exit 1; }
grep -q 'NAUTILUS_VISIBLE=1' <<<"$S" || { echo "not visible"; exit 1; }
P=docs/screens/T395-nautilus.png; [ -s "$P" ] || { echo "no png"; exit 1; }
python3 - "$P" <<'PY'
import sys; from PIL import Image, ImageStat
im=Image.open(sys.argv[1]).convert('L'); s=ImageStat.Stat(im)
print(f"mean {s.mean[0]:.1f} stddev {s.stddev[0]:.1f}")
assert s.mean[0]>20 and s.stddev[0]>8, 'black/blank screenshot'
PY
echo PASS
