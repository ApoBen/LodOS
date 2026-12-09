#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
F="scripts/phone-guest-panvk.sh scripts/phone-ime-e2e.sh scripts/phone-input-test.sh scripts/phone-krita.sh scripts/phone-launcher-desktop-test.sh scripts/phone-mangohud.sh scripts/phone-mesa-egl-build.sh scripts/phone-nautilus.sh scripts/phone-nav.sh scripts/phone-phosh-gpu.sh scripts/phone-phosh-session.sh scripts/phone-proot-ioctl-bench.sh scripts/phone-reopen-test.sh "
for f in $F; do bash -n $f || { echo "syntax $f"; exit 1; }; head -8 $f | grep -q '^# Usage:' || { echo "no Usage $f"; exit 1; }; done
[ -z "$(git diff -U0 HEAD -- $F | grep -E '^(-[^-]|\+[^+#])')" ] || { echo "non-comment change"; exit 1; }
echo PASS
