#!/bin/bash
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -q '^RESULT: HYPERFRAMES_RENDER=1 SELFTEST_FRAMES_OK=1' orch/tasks/T670.md || { echo "no RESULT"; exit 1; }
[ -x scripts/hyperframes-render.sh ] && [ -d docs/promo/hyperframes ] && [ -x scripts/make-promo-video.sh ] || exit 1
grep -qi hyperframes scripts/hyperframes-render.sh || exit 1
echo PASS
