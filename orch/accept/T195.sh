#!/bin/bash
set -e; set -o pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS
S=scripts/fetch-hangover.sh
test -f "$S"; bash -n "$S"
timeout 40m bash "$S" 2>&1 | tail -5
M=build/hangover/MANIFEST.txt; test -s "$M"
T=$(ls build/dl/hangover/*.tar | head -1); test -s "$T"
A=$(sha256sum "$T" | cut -d' ' -f1)
grep -q "^tar_sha256=$A$" "$M" || { echo "tar sha mismatch vs manifest"; exit 1; }
grep -q "^expected_sha256=$A$" "$M" || { echo "expected sha != actual"; exit 1; }
F=$(grep '^arm64ecfex=' "$M" | cut -d= -f2-); W=$(grep '^wine=' "$M" | cut -d= -f2-)
test -s "build/hangover/root/${F#build/hangover/root/}" || test -s "$F" || { echo "libarm64ecfex.dll missing: $F"; exit 1; }
WP="build/hangover/root/${W#build/hangover/root/}"; [ -e "$WP" ] || WP="$W"
file -L "$WP" | grep -q 'ARM aarch64' || { file -L "$WP"; echo "wine loader not aarch64"; exit 1; }
grep -q "$A" docs/research/S4-wine-prebuilt.md || { echo "doc lacks sha"; exit 1; }
grep -q '^deps=' "$M"
echo "sha=$A wine=$W fex=$F"; echo PASS
