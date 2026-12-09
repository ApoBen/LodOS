#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
F="scripts/phone-app-desktop-test.sh scripts/phone-app-launch-bench.sh scripts/phone-app-probe.sh scripts/phone-app-rootfs.sh scripts/phone-app-scroll.sh scripts/phone-app-shim-check.sh scripts/phone-app-smoke.sh scripts/phone-app-startup.sh scripts/phone-app-zc.sh scripts/phone-artcraft.sh scripts/phone-audio-test.sh scripts/phone-bench.sh scripts/phone-colortest.sh "
for f in $F; do bash -n $f || { echo "syntax $f"; exit 1; }; head -8 $f | grep -q '^# Usage:' || { echo "no Usage $f"; exit 1; }; done
[ -z "$(git diff -U0 HEAD -- $F | grep -E '^(-[^-]|\+[^+#])')" ] || { echo "non-comment change"; exit 1; }
echo PASS
