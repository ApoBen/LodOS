#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: SHOTS=9 REVIEWED=1' orch/tasks/T662.md || { echo "no RESULT"; exit 1; }
for i in home bazaar kicad flatpak2 steam game hades gamepad settings; do [ -s docs/site/img/$i.webp ] || { echo "missing $i"; exit 1; }; grep -q "img/$i.webp" docs/site/index.html || echo "note: $i not referenced"; done
echo PASS
