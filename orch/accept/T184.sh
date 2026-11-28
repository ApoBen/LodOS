#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
S=scripts/build-panvk-jim-glibc.sh
[ -x $S ] || { echo "no $S"; exit 1; }
grep -q '58f2c55' $S || { echo "commit not pinned"; exit 1; }
L=build/panvk-jim-glibc/libvulkan_panfrost.so; J=build/panvk-jim-glibc/panfrost_icd.aarch64.json
[ -f $L ] && [ -f $J ] || { echo "missing outputs"; exit 1; }
file $L | grep -q 'ARM aarch64' || { echo "not aarch64"; exit 1; }
readelf -d $L | grep -q 'libc.so.6' || { echo "not glibc"; exit 1; }
strings $L > /tmp/T184.str
grep -q '/dev/mali' /tmp/T184.str || { echo "no /dev/mali string"; exit 1; }
grep -qi 'kbase' /tmp/T184.str || { echo "no kbase string"; exit 1; }
grep -q 'libvulkan_panfrost' $J || { echo "bad json"; exit 1; }
grep -q 'mali-panvk' THIRD_PARTY.md || { echo "no THIRD_PARTY row"; exit 1; }
grep -q '## T184 build' docs/research/kbase-license.md || { echo "no doc section"; exit 1; }
if ls patches/mali-panvk/*.patch >/dev/null 2>&1; then grep -qi 'upstreamable' patches/mali-panvk/README.md || { echo "patch README incomplete"; exit 1; }; fi
T=$(git ls-files -co --exclude-standard -- third_party/src | head -1); [ -z "$T" ] || { echo "third_party src tracked"; exit 1; }
echo PASS
