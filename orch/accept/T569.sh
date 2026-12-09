#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
F="scripts/test-game-run.sh scripts/test-stall-capture.sh scripts/test-systemd-shim.sh tests/orch/keeper-flag-test.sh tools/ahbprobe/build.sh tools/ahbprobe/run.sh tools/colortest/build.sh tools/glesprobe/build.sh tools/turnipprobe/build.sh tools/vklayer-smoke/run.sh "
for f in $F; do bash -n $f || { echo "syntax $f"; exit 1; }; head -8 $f | grep -q '^# Usage:' || { echo "no Usage $f"; exit 1; }; done
[ -z "$(git diff -U0 HEAD -- $F | grep -E '^(-[^-]|\+[^+#])')" ] || { echo "non-comment change"; exit 1; }
echo PASS
