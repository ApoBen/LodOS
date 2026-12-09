#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
F="scripts/pc-audio-test.sh scripts/pc-build-mesa-gpu-guest.sh scripts/pc-build-wlroots-nodrm-guest.sh scripts/pc-gamemode-swwsi.sh scripts/pc-glesprobe-guest.sh scripts/pc-gnome-shell-nested-proof.sh scripts/pc-phoc-gles.sh scripts/pc-phosh-apps.sh scripts/pc-phosh-gpu.sh scripts/pc-phosh-home.sh scripts/pc-phosh-osk.sh scripts/pc-phosh-session.sh scripts/pc-systemd-shim-session.sh "
for f in $F; do bash -n $f || { echo "syntax $f"; exit 1; }; head -8 $f | grep -q '^# Usage:' || { echo "no Usage $f"; exit 1; }; done
[ -z "$(git diff -U0 HEAD -- $F | grep -E '^(-[^-]|\+[^+#])')" ] || { echo "non-comment change"; exit 1; }
echo PASS
