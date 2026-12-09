#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
F="native/vk-bridge/build-e2e.sh native/vk-bridge/build-host.sh native/vk-bridge/build-transport.sh native/vk-bridge/test/desc_template_test.sh native/vk-bridge/test/host_compute.sh native/vk-bridge/test/host_mapsync.sh native/vk-bridge/test/host_syncfd.sh native/vk-bridge/test/host_triangle.sh native/vk-bridge/test/host_wsi.sh native/vk-bridge/test/host_zink.sh "
for f in $F; do bash -n $f || { echo "syntax $f"; exit 1; }; head -8 $f | grep -q '^# Usage:' || { echo "no Usage $f"; exit 1; }; done
[ -z "$(git diff -U0 HEAD -- $F | grep -E '^(-[^-]|\+[^+#])')" ] || { echo "non-comment change"; exit 1; }
echo PASS
