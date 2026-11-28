#!/bin/bash
set -e; export LC_ALL=C.UTF-8; cd "$(git rev-parse --show-toplevel)"
for f in docs/DEVICES.md docs/FAQ.md docs/FAQ.tr.md; do [ -f $f ] || { echo "no $f"; exit 1; }; done
[ $(grep -c '^|' docs/DEVICES.md) -ge 8 ] || { echo "matrix thin"; exit 1; }
grep -qi 'G720' docs/DEVICES.md && grep -qi 'Adreno' docs/DEVICES.md && grep -qi 'PanVK' docs/DEVICES.md && grep -qi 'Turnip' docs/DEVICES.md || exit 1
q=$(grep -cE '^(##+ |\*\*).*\?' docs/FAQ.md); [ $q -ge 20 ] || { echo "faq $q"; exit 1; }
qt=$(grep -cE '^(##+ |\*\*).*\?' docs/FAQ.tr.md); [ $qt -ge 20 ] || { echo "faq tr $qt"; exit 1; }
[ $(grep -o '[ğüşıöçİ]' docs/FAQ.tr.md | wc -l) -ge 80 ] || { echo "not tr"; exit 1; }
for r in README.md README.tr.md; do grep -q DEVICES.md $r && grep -q FAQ $r || { echo "links $r"; exit 1; }; done
bad=0; for p in $(grep -ohE '`[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+`' docs/DEVICES.md docs/FAQ.md | tr -d '`' | sort -u); do [ -e "$p" ] || { echo "missing $p"; bad=1; }; done; [ $bad = 0 ]
echo PASS
