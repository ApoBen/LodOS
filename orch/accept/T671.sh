#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: BLENDER_GPU=1 EEVEE_RENDER=1' orch/tasks/T671.md || { echo "no RESULT"; exit 1; }
for s in gpu eevee render; do [ -s docs/screens/T671-blender-$s.png ] || { echo "no $s shot"; exit 1; }; done
grep -qi blender docs/promo/CREDITS.md || { echo "demo file credit missing"; exit 1; }
echo PASS
