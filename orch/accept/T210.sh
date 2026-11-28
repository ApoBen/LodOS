#!/bin/bash
set -e; set -o pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS
S=scripts/check-patch-docs.py; [ -f $S ] || { echo "no script"; exit 1; }
O=$(python3 -I $S . 2>&1) || { echo "$O" | tail -20; exit 1; }
echo "$O" | tail -2; grep -q '^OK ' <<<"$O" || exit 1
git diff --quiet HEAD -- 'patches/*.patch' 'patches/**/*.patch' || { echo "patch files modified"; exit 1; }
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
mkdir -p $W/patches/a $W/patches/b; touch $W/patches/a/0001-x.patch $W/patches/b/0002-y.patch
printf 'what why test upstreamable 0001-x.patch\n' > $W/patches/a/README.md
printf 'what why\n' > $W/patches/b/README.md; : > $W/UPSTREAM.md
set +e; E=$(python3 -I $S $W 2>&1); rc=$?; set -e
[ $rc = 1 ] || { echo "bad tree rc=$rc want 1"; exit 1; }
grep -q '0002-y.patch' <<<"$E" || { echo "missing undocumented patch report"; exit 1; }
grep -q '0001-x' <<<"$E" && { echo "false positive on documented patch"; exit 1; }
echo PASS
