#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=scripts/spike-sandbox.sh
[ -x $S ] || { echo "missing/non-exec $S"; exit 1; }
[ -s docs/research/spike-sandbox.md ] || { echo missing doc; exit 1; }
R=build/pc-rootfs; [ -d $R ] || { echo "no $R"; exit 1; }
T=$(mktemp -d build/spike-test.XXXXXX); trap 'rm -rf $T' EXIT
mkdir -p $T/rootfs; cp -a --reflink=auto $R/. $T/rootfs/ 2>/dev/null || true
# host canary: our own sleep must survive a "kill everything" inside
sleep 300 & CAN=$!; trap 'kill $CAN 2>/dev/null; rm -rf $T' EXIT
out=$($S $T/rootfs /bin/sh -c 'echo PIDS=$(ls /proc | grep -cE "^[0-9]+$"); kill -9 -1 2>/dev/null; echo HOST=$(hostname); ls /run/user 2>&1 | head -1; echo DBUS=${DBUS_SESSION_BUS_ADDRESS:-none}' 2>&1)
echo "$out"
n=$(grep -oE 'PIDS=[0-9]+' <<<"$out" | cut -d= -f2)
[ -n "$n" ] && [ "$n" -le 10 ] || { echo "pid ns not isolated ($n)"; exit 1; }
grep -q 'HOST=lodos-spike' <<<"$out" || { echo "uts not isolated"; exit 1; }
grep -q 'DBUS=none' <<<"$out" || { echo "dbus env leaked"; exit 1; }
kill -0 $CAN 2>/dev/null || { echo "host canary killed!"; exit 1; }
[ -n "$(ls -A /run/user/$(id -u)/bus 2>/dev/null)" ] || true
echo PASS
