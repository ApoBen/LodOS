#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
[ -x scripts/pc-gamemode.sh ] || { echo "no script"; exit 1; }
! grep -qE '^[^#]*\b(phoc|phosh|pkill|killall)\b' scripts/pc-gamemode.sh || { echo "phoc/phosh/pkill in script"; exit 1; }
grep -q -- '-rootless' scripts/pc-gamemode.sh && { echo "rootless forbidden"; exit 1; }
S=$(sed -n '/^## PC game mode T420/,/^## [^P]/p' docs/research/gamenative-reuse.md)
for k in GAME_MODE=1 XWAYLAND=1 X11_WINDOW=1; do grep -q "$k" <<<"$S" || { echo "missing $k"; exit 1; }; done
P=docs/screens/T420-gamemode-x11.png; [ -s $P ] || { echo "no png"; exit 1; }
python3 - $P <<'PY'
import sys; from PIL import Image, ImageStat
s=ImageStat.Stat(Image.open(sys.argv[1]).convert('L')); print(f"mean {s.mean[0]:.1f} sd {s.stddev[0]:.1f}")
assert s.mean[0]>15 and s.stddev[0]>8
PY
echo PASS
