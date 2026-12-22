#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
bash orch/accept/T177.sh
grep -q 'zenithblue' scripts/build-panvk-kbase-glibc.sh || { echo "script does not use zenithblue src"; exit 1; }
T=$(git ls-files -co --exclude-standard -- '*.c' '*.h' '*.patch' '*.cpp' | xargs -r grep -l 'KBASE_IOCTL_' 2>/dev/null || true)
[ -z "$T" ] || { echo "kbase UAPI code tracked in git: $T"; exit 1; }
grep -q 'panvk-kbase-NOTICE' patches/panvk-kbase/README.md || { echo "README lacks licence note"; exit 1; }
echo PASS
