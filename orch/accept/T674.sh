#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: KICAD_BOARD=1' orch/tasks/T674.md || { echo "no RESULT"; exit 1; }
[ -s docs/screens/T674-kicad.png ] && ls docs/promo/kicad/lodos-board/*.kicad_pcb >/dev/null || exit 1
echo PASS
