#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
[ -n "${TABLET_SERIAL:-}" ] || { echo "no TABLET_SERIAL"; exit 1; }
T="adb -s $TABLET_SERIAL"
bash tools/turnipprobe/build.sh >/tmp/T137.build.log 2>&1 || { tail -20 /tmp/T137.build.log; exit 1; }
file -L tools/turnipprobe/turnipprobe | grep -q 'ARM aarch64'
test -s build/turnip/libvulkan_freedreno.so
$T shell mkdir -p /data/local/tmp/lodos-turnip
$T push tools/turnipprobe/turnipprobe build/turnip/libvulkan_freedreno.so /data/local/tmp/lodos-turnip/ >/dev/null
O=$($T shell 'cd /data/local/tmp/lodos-turnip && chmod 755 turnipprobe && ./turnipprobe ./libvulkan_freedreno.so 2>&1; echo RC=$?')
echo "$O" | tail -20
grep -q 'RC=0' <<<"$O" || { echo "probe failed"; exit 1; }
grep -qiE '^DEVICE name=.*(turnip|adreno).*740' <<<"$O" || { echo "no Adreno 740 device"; exit 1; }
grep -q '^DEVICE_OK' <<<"$O" || { echo "device/memory step failed"; exit 1; }
grep -qi 'adreno' docs/research/turnip-tablet.md
echo PASS
