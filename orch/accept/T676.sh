#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q "^RESULT: TOUCH_ROTATED=1 PORTRAIT_OK=1" orch/tasks/T676.md || { echo "no RESULT"; exit 1; }
[ -s patches/wlroots/0006-lodos-touch-follow-output-transform.patch ] || exit 1
echo PASS
