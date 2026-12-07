#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=$(sed -n '/^## App session scroll T394/,/^## [^A]/p' docs/research/phone-zero-copy.md)
[ -n "$S" ] || { echo "no section"; exit 1; }
[ -x scripts/phone-app-scroll.sh ] || { echo "no script"; exit 1; }
f=$(grep -oE 'APP_SCROLL_FPS=[0-9]+' <<<"$S" | tail -1 | cut -d= -f2); [ -n "$f" ] || { echo "no fps"; exit 1; }
d=$(grep -oE 'SCROLL_DIFF=[0-9.]+' <<<"$S" | tail -1 | cut -d= -f2); awk -v d="${d:-0}" 'BEGIN{exit !(d>0)}' || { echo "no scroll diff"; exit 1; }
! grep -qi 'CLIENT=.*nautilus' <<<"$S" || { echo "nautilus not allowed"; exit 1; }
grep -qiE 'RENDERER=.*(zink|panvk|mali|gl|cairo)' <<<"$S" || { echo "renderer not GPU"; exit 1; }
! grep -qi 'RENDERER=.*llvmpipe' <<<"$S" || { echo "llvmpipe"; exit 1; }
[ -s docs/screens/T394-scroll.png ] || { echo "no png"; exit 1; }
[ "$f" -ge 30 ] || { echo "scroll fps $f < 30"; exit 1; }
echo "PASS fps=$f"
