#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -q '038-crc-init-kmod-munmap' scripts/build-panvk-kbase-glibc.sh || { echo "038 not in build"; exit 1; }
grep -q '038' patches/panvk-kbase/README.md || { echo "README missing 038"; exit 1; }
F=$(find third_party/src build -path "*panfrost/vulkan/panvk_image.c" 2>/dev/null || true); [ -n "$F" ] && grep -lq pan_kmod_bo_munmap $F || { echo "patched source not found"; exit 1; }
echo PASS
