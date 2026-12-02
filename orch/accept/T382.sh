#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=$(sed -n '/^## App session smoothness T382/,$p' docs/research/phone-zero-copy.md)
[ -n "$S" ] || { echo "no section"; exit 1; }
f=$(grep -oE 'APP_SCROLL_FPS=[0-9]+' <<<"$S" | tail -1 | cut -d= -f2); [ -n "$f" ] || { echo "no fps"; exit 1; }
[ "$f" -ge 30 ] || { echo "scroll fps $f < 30"; exit 1; }
grep -qiE 'RENDERER=.*(zink|panvk|mali|gl)' <<<"$S" || { echo "renderer not GPU"; exit 1; }
! grep -qi 'RENDERER=.*llvmpipe' <<<"$S" || { echo "llvmpipe"; exit 1; }
echo PASS
