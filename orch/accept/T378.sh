#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
P=patches/panvk-kbase/0004-kbase-faultlog.patch
[ -s "$P" ] || { echo "no $P"; exit 1; }
for s in PANVK_KBASE_FAULTLOG KBASE_BO KBASE_FAULT; do grep -q "$s" "$P" || { echo "patch lacks $s"; exit 1; }; done
grep -q '0004-kbase-faultlog' patches/panvk-kbase/README.md || { echo "README missing 0004"; exit 1; }
bash scripts/build-panvk-kbase-glibc.sh > /tmp/T378.build.log 2>&1 || { tail -20 /tmp/T378.build.log; echo "build failed"; exit 1; }
SO=$(find build/panvk-kbase-glibc -name 'libvulkan_panfrost.so' -newer "$P" | head -1)
[ -n "$SO" ] || { echo "no rebuilt .so newer than patch"; exit 1; }
strings "$SO" | grep -q 'KBASE_FAULT exception=' || { echo ".so lacks KBASE_FAULT string"; exit 1; }
strings "$SO" | grep -q 'KBASE_BO op=' || { echo ".so lacks KBASE_BO string"; exit 1; }
echo PASS
