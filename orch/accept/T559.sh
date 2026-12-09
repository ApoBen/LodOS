#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
F="scripts/phone-rootfs.sh scripts/phone-startup-timeline.sh scripts/phone-steam-load-test.sh scripts/phone-steam-overlay-test.sh scripts/phone-steam-test.sh scripts/phone-steam-ui-test.sh scripts/phone-sudo-test.sh scripts/phone-systemd-shim-smoke.sh scripts/phone-terminal-smoke.sh scripts/phone-venus-spike.sh scripts/phone-vkwrap-spike.sh scripts/phone-winlator.sh scripts/phone-wlroots-build.sh "
for f in $F; do bash -n $f || { echo "syntax $f"; exit 1; }; head -8 $f | grep -q '^# Usage:' || { echo "no Usage $f"; exit 1; }; done
[ -z "$(git diff -U0 HEAD -- $F | grep -E '^(-[^-]|\+[^+#])')" ] || { echo "non-comment change"; exit 1; }
echo PASS
