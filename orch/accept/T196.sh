#!/bin/bash
set -e; set -o pipefail
export LC_ALL=C
cd /mnt/SSD/LodOS
S=scripts/tablet-hangover-smoke.sh
test -f "$S"; bash -n "$S"; test -f tests/win/hello.c
! grep -q 'box64' "$S" || { echo "no box64 fallback allowed"; exit 1; }
O=$(timeout 50m bash "$S" 2>&1) || { tail -40 <<<"$O"; echo "script rc!=0"; exit 1; }
tail -15 <<<"$O"
grep -qE '^WINE_VERSION=wine-1[0-9]' <<<"$O" || { echo "no wine version"; exit 1; }
grep -q '^LODOS_WIN_OK 8' <<<"$O" || { echo "hello.exe x86_64 did not run"; exit 1; }
test -s build/tablet-hangover/smoke.log
echo PASS
