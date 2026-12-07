#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
P=$(ls patches/panvk-kbase/0007-*.patch 2>/dev/null | head -1); [ -s "$P" ] || { echo "no 0007 patch"; exit 1; }
grep -q 'tiler_work_estimate' "$P" || { echo "patch does not set tiler_work_estimate"; exit 1; }
grep -q '0007' patches/panvk-kbase/README.md || { echo "README row missing"; exit 1; }
bash scripts/check-patches.sh >/dev/null || { echo "check-patches failed"; exit 1; }
L=build/panvk-kbase-glibc/libvulkan_panfrost.so
if [ ! -s "$L" ] || [ "$P" -nt "$L" ]; then
  O=$(timeout 90m bash scripts/build-panvk-kbase-glibc.sh 2>&1) || { tail -40 <<<"$O"; echo "build failed"; exit 1; }
fi
[ -s "$L" ] && [ "$L" -nt "$P" ] || { echo "lib not rebuilt after patch"; exit 1; }
file "$L" | grep -q aarch64 || { echo "not aarch64"; exit 1; }
echo PASS
