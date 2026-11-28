#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
[ -n "${TABLET_SERIAL:-}" ] || { echo "no TABLET_SERIAL"; exit 1; }
O=$(TABLET_SERIAL=$TABLET_SERIAL timeout 30m bash scripts/tablet-guest-turnip.sh 2>&1) || { echo "$O" | tail -30; echo "script rc!=0"; exit 1; }
echo "$O" | tail -12
grep -qE '^DEVICE .*Turnip' <<<"$O" || { echo "no Turnip device in guest"; exit 1; }
grep -q '^COMPUTE_OK sum=1048576 ' <<<"$O" || { echo "compute failed"; exit 1; }
! grep -qiE 'llvmpipe|lavapipe|swiftshader' <<<"$O" || { echo "sw renderer"; exit 1; }
grep -q '## Guest glibc (T144)' docs/research/turnip-tablet.md
echo PASS
