#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
F="scripts/ahb-e2e-test.sh scripts/build-audio-relay.sh scripts/build-mesa-pc.sh scripts/build-panvk-jim-glibc.sh scripts/build-panvk-kbase-glibc.sh scripts/build-proot-pc.sh scripts/build-proot.sh scripts/build-shm-fill.sh scripts/build-systemd-shim.sh scripts/build-termux-jni.sh scripts/build-turnip-android.sh scripts/build-turnip-glibc.sh scripts/build-vk-layer.sh "
for f in $F; do bash -n $f || { echo "syntax $f"; exit 1; }; head -8 $f | grep -q '^# Usage:' || { echo "no Usage $f"; exit 1; }; done
[ -z "$(git diff -U0 HEAD -- $F | grep -E '^(-[^-]|\+[^+#])')" ] || { echo "non-comment change"; exit 1; }
echo PASS
