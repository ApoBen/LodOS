#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
D=docs/research/kbase-license.md
S=$(awk '/^## kbase_kmod provenance \(T188\)/{f=1;next} /^## /{f=0} f' $D)
[ -n "$S" ] || { echo "no section"; exit 1; }
for k in KMOD_LINES KMOD_HEADER KMOD_INCLUDES GPL_HEADERS IOCTL_DEFS UPSTREAM_MESA VERDICT; do grep -q "$k=" <<<"$S" || { echo "missing $k"; exit 1; }; done
grep -qE 'VERDICT=(shippable|ask-author|not-shippable)' <<<"$S" || { echo "bad verdict"; exit 1; }
F=third_party/src/mali-panvk/src/panfrost/lib/kmod/kbase_kmod.c
[ -f $F ] || { echo "source missing"; exit 1; }
n=$(wc -l <$F); grep -q "KMOD_LINES=$n" <<<"$S" || { echo "KMOD_LINES wrong (real $n)"; exit 1; }
# every real include must be listed
for i in $(grep -hoE '^#include [<"][^>"]+' $F | sed 's/^#include [<"]//'); do grep -qF "$i" <<<"$S" || { echo "include $i not listed"; exit 1; }; done
echo PASS
