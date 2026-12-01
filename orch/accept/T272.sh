#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
S=scripts/pc-build-wlroots-nodrm-guest.sh; L=build/wlroots-nodrm
grep -q 'rt-libs' $S || { echo "script lacks rt-libs"; exit 1; }
grep -qE 'pc-rootfs/usr/lib/x86_64-linux-gnu["/]*[[:space:]]*$|rpath[^ ]*pc-rootfs' $S && { echo "whole pc-rootfs on rpath"; exit 1; }
[ $L/libwlroots-0.18.so -nt $S ] || { echo "lib older than script: rebuild"; exit 1; }
R=$(readelf -d $L/libwlroots-0.18.so | grep -E 'RUNPATH|RPATH' || true)
grep -q 'ORIGIN/rt-libs' <<<"$R" || { echo "no RUNPATH rt-libs: $R"; exit 1; }
for f in libdisplay-info.so.2 libliftoff.so.0; do [ -e $L/rt-libs/$f ] || { echo "missing rt-libs/$f"; exit 1; }; done
n=$(ls $L/rt-libs | wc -l); [ "$n" -le 3 ] || { echo "rt-libs too broad ($n)"; exit 1; }
bash orch/accept/T268.sh >/dev/null 2>&1 || { echo "T268 regressed"; exit 1; }
echo PASS
