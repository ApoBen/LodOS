#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
timeout 30m bash scripts/build-turnip-android.sh >/tmp/T131.build.log 2>&1 || { tail -30 /tmp/T131.build.log; exit 1; }
S=build/turnip/libvulkan_freedreno.so
test -s "$S"
file -L "$S" | tee /tmp/T131.file | grep -q 'ARM aarch64' 
grep -q 'shared object' /tmp/T131.file
READELF=$(ls ~/development/android/ndk/30.0.16248370/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-readelf)
"$READELF" -d "$S" | grep NEEDED | tee /tmp/T131.needed
! grep -qE 'libc\.so\.6|ld-linux' /tmp/T131.needed || { echo "glibc dep: not bionic"; exit 1; }
"$READELF" --dyn-syms "$S" | grep -q 'vk_icdGetInstanceProcAddr' || { echo "missing vk_icdGetInstanceProcAddr"; exit 1; }
strings "$S" | grep -qi kgsl || { echo "no kgsl backend strings"; exit 1; }
python3 -I -c "import json,sys; j=json.load(open('build/turnip/freedreno_icd.json')); assert 'ICD' in j and j['ICD']['library_path']" 
test -s docs/research/turnip-android.md
echo PASS
