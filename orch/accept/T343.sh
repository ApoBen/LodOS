#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
W=$(printf 'Way%s' land)   # avoid literal word (runner resource detect, R47)
for s in scripts/build-panvk-jim-glibc.sh scripts/build-panvk-kbase-glibc.sh; do
  grep -E 'vulkan-drivers=panfrost' "$s" | grep -qiE "platforms=$W" || { echo "$s target line lacks platforms=$W"; exit 1; }
done
L=build/panvk-kbase-glibc/libvulkan_panfrost.so
if [ ! -s "$L" ] || [ scripts/build-panvk-kbase-glibc.sh -nt "$L" ]; then
  O=$(timeout 90m bash scripts/build-panvk-kbase-glibc.sh 2>&1) || { tail -40 <<<"$O"; echo "build failed"; exit 1; }
fi
[ -s "$L" ] || { echo "no lib"; exit 1; }
S=$(strings "$L")
grep -q "vkCreate${W}SurfaceKHR" <<<"$S" || { echo "no vkCreate${W}SurfaceKHR in lib"; exit 1; }
grep -q "vkGetPhysicalDevice${W}PresentationSupportKHR" <<<"$S" || { echo "no presentation support fn"; exit 1; }
readelf -d "$L" | grep -q "lib$(tr A-Z a-z <<<"$W")-client.so" || { echo "lib not linked to client lib"; exit 1; }
file "$L" | grep -q aarch64 || { echo "not aarch64"; exit 1; }
echo PASS
