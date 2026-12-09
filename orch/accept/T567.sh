#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
F="native/vk-bridge/test/host_zink_norender.sh native/vk-bridge/test/host_zinkwsi.sh scripts/guest/audio-start.sh scripts/guest/audio-test.sh scripts/lib/keyboard-env.sh scripts/phone-guest-panvk.sh scripts/phone-ime-e2e.sh scripts/phone-input-test.sh scripts/phone-krita.sh scripts/phone-launcher-desktop-test.sh "
for f in $F; do bash -n $f || { echo "syntax $f"; exit 1; }; head -8 $f | grep -q '^# Usage:' || { echo "no Usage $f"; exit 1; }; done
[ -z "$(git diff -U0 HEAD -- $F | grep -E '^(-[^-]|\+[^+#])')" ] || { echo "non-comment change"; exit 1; }
echo PASS
