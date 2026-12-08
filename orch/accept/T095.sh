#!/bin/bash
set -e
cd /mnt/SSD/LodOS
f=patches/bionic-vulkan-wrapper/README.md
test -s "$f"
for p in 0001 0002; do grep -q "^## $p" "$f" || { echo "missing section $p"; exit 1; }; done
for k in What Why Test Upstreamable; do n=$(grep -c "^$k:" "$f"); [ "$n" -ge 2 ] || { echo "need >=2 $k: lines"; exit 1; }; done
grep -qE 'https?://' "$f" || { echo "no upstream url"; exit 1; }
git diff --quiet HEAD -- patches/bionic-vulkan-wrapper/*.patch || { echo "patches modified"; exit 1; }
echo PASS
