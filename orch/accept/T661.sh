#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: FINAL=4 FRAMES_OK=1' orch/tasks/T661.md || { echo "no RESULT"; exit 1; }
for l in en tr; do for o in landscape portrait; do [ -s docs/promo/lodos-promo-60s-$l-$o.mp4 ] || { echo "missing $l $o"; exit 1; }; done; done
echo PASS
