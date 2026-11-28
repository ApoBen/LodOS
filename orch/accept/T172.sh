#!/bin/bash
set -e
cd /mnt/SSD/LodOS
f=docs/research/zero-copy-display.md
test -s $f
for k in wlroots-android-bridge tawc tawcroot ASurfaceTransaction proot; do grep -qi "$k" $f || { echo "missing: $k"; exit 1; }; done
[ "$(wc -w < $f)" -ge 600 ] || { echo "too short"; exit 1; }
grep -qiE '^#+ .*plan' $f || { echo "no plan section"; exit 1; }
echo PASS
