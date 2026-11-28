#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
O=$(timeout 90m bash scripts/build-panvk-kbase-glibc.sh 2>&1) || { tail -30 <<<"$O"; echo "build rc!=0"; exit 1; }
L=build/panvk-kbase-glibc/libvulkan_panfrost.so
J=$(ls build/panvk-kbase-glibc/*icd*.json | head -1)
test -s "$L" && test -s "$J"
F=$(file -L "$L"); grep -q 'ARM aarch64' <<<"$F" || { echo "not aarch64: $F"; exit 1; }
! grep -qi 'android' <<<"$F" || { echo "bionic, not glibc: $F"; exit 1; }
nm -D --defined-only "$L" | grep -q vk_icdGetInstanceProcAddr || { echo "no vk_icd export"; exit 1; }
S=$(strings "$L"); grep -q '/dev/mali' <<<"$S" || { echo "no kbase /dev/mali path compiled in"; exit 1; }
grep -qi kbase <<<"$S" || { echo "no kbase symbols/strings"; exit 1; }
grep -q libvulkan_panfrost "$J"
test -s patches/panvk-kbase/README.md
grep -qiE 'license' patches/panvk-kbase/README.md
echo "LIB $F"; echo PASS
