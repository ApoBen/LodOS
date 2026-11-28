#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
ls patches/tawc/0001-*.patch >/dev/null
test -s patches/tawc/README.md && grep -qi 'upstream' patches/tawc/README.md
grep -qi 'tawc' UPSTREAM.md
grep -q 'patches/tawc' scripts/tawcroot-spike.sh
O=$(timeout 40m bash scripts/tawcroot-spike.sh 2>&1) || { tail -30 <<<"$O"; echo "script rc!=0"; exit 1; }
grep -E '^(TIME|TAWCROOT_)' <<<"$O" || true
P=$(grep -E '^TAWCROOT_OK pwd' <<<"$O" | head -1)
grep -qE '=> /[a-z]*\s*$' <<<"$P" || { echo "pwd wrong: $P"; exit 1; }
! grep -E '^TAWCROOT_' <<<"$O" | grep -q 'getcwd' || { echo "getcwd error remains"; exit 1; }
grep -q '^TAWCROOT_OK apt-get' <<<"$O"
echo PASS
