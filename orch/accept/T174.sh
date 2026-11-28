#!/bin/bash
set -e
cd /mnt/SSD/LodOS
D=docs/research/zero-copy-display-labwc.md
test -s $D
W=$(wc -w < $D); [ "$W" -ge 600 ] || { echo "too short $W"; exit 1; }
for k in ASurfaceTransaction_setBuffer AHardwareBuffer -i:fence -i:gralloc -i:mali -i:verdict; do
  case $k in -i:*) grep -qi "${k#-i:}" $D || { echo "missing $k"; exit 1; };; *) grep -q "$k" $D || { echo "missing $k"; exit 1; };; esac
done
N=$(grep -cE '[A-Za-z0-9_/.-]+\.(c|h|cpp|kt):[0-9]+' $D || true); [ "$N" -ge 5 ] || { echo "need >=5 file:line refs, got $N"; exit 1; }
echo PASS
