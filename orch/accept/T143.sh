#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
L=build/turnip-glibc/libvulkan_freedreno.so
[ -f "$L" ] && [ scripts/build-turnip-glibc.sh -ot "$L" ] || { timeout 50m bash scripts/build-turnip-glibc.sh >/tmp/T143.log 2>&1 || { tail -30 /tmp/T143.log; exit 1; }; }
[ -f "$L" ] || { echo "no lib"; exit 1; }
H=$(readelf -h "$L"); grep -q 'AArch64' <<<"$H" || { echo "not aarch64"; exit 1; }
D=$(readelf -d "$L"); grep -q 'libc.so.6' <<<"$D" || { echo "not glibc"; exit 1; }
! grep -qE 'liblog.so|libandroid|libnativewindow' <<<"$D" || { echo "bionic deps"; exit 1; }
S=$(readelf -W --dyn-syms "$L"); grep -q 'vk_icdGetInstanceProcAddr' <<<"$S" || { echo "no vk_icd export"; exit 1; }
strings "$L" | grep -q 'kgsl' || { echo "no kgsl kmd"; exit 1; }
J=build/turnip-glibc/freedreno_icd.json; grep -q 'library_path' "$J"
grep -q '## glibc KGSL build (T143)' docs/research/turnip-tablet.md
bash scripts/check-patches.sh >/dev/null
echo PASS
