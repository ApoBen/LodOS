#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
F="scripts/phone-desktop-check.sh scripts/phone-desktop-scale-test.sh scripts/phone-desktop.sh scripts/phone-display-test.sh scripts/phone-files.sh scripts/phone-gamecenter-test.sh scripts/phone-gamemode-test.sh scripts/phone-gnome-shell.sh scripts/phone-gpu-client.sh scripts/phone-gpu-ladder.sh scripts/phone-gpu-safety.sh scripts/phone-guest-display-test.sh scripts/phone-guest-lib.sh "
for f in $F; do bash -n $f || { echo "syntax $f"; exit 1; }; head -8 $f | grep -q '^# Usage:' || { echo "no Usage $f"; exit 1; }; done
[ -z "$(git diff -U0 HEAD -- $F | grep -E '^(-[^-]|\+[^+#])')" ] || { echo "non-comment change"; exit 1; }
echo PASS
