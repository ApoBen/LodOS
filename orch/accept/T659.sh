#!/bin/bash
# reopened 12-11: real flatpak icon on the PHONE app grid (coordinator also looks at the shot)
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: FLATPAK_ICON_OK=1 SHOT=docs/screens/T659-phone-grid.png' orch/tasks/T659.md || { echo "no RESULT"; exit 1; }
[ -s docs/screens/T659-phone-grid.png ] || { echo "no shot"; exit 1; }
[ ! -e docs/screens/T659-grid.png ] || { echo "wrong evidence still present"; exit 1; }
echo PASS
