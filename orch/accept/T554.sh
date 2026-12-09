#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
F="scripts/build-wxtest.sh scripts/build-xkbcommon.sh scripts/check-patches.sh scripts/ci-native.sh scripts/collect-device-info.sh scripts/fetch-box64-glibc.sh scripts/fetch-gamenative.sh scripts/flatpak-run-test.sh scripts/flatpak-spawner-selftest.sh scripts/guest-vkicd-test.sh scripts/guest-vkwork-test.sh scripts/native-health.sh scripts/pc-app-matrix.sh "
for f in $F; do bash -n $f || { echo "syntax $f"; exit 1; }; head -8 $f | grep -q '^# Usage:' || { echo "no Usage $f"; exit 1; }; done
[ -z "$(git diff -U0 HEAD -- $F | grep -E '^(-[^-]|\+[^+#])')" ] || { echo "non-comment change"; exit 1; }
echo PASS
