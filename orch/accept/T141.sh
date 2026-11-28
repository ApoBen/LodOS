#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
[ -n "${TABLET_SERIAL:-}" ] || { echo "no TABLET_SERIAL"; exit 1; }
T="adb -s $TABLET_SERIAL"
bash tools/turnipprobe/build.sh >/tmp/T141.build.log 2>&1 || { tail -20 /tmp/T141.build.log; exit 1; }
$T shell mkdir -p /data/local/tmp/lodos-turnip
$T push tools/turnipprobe/turnipprobe build/turnip/libvulkan_freedreno.so /data/local/tmp/lodos-turnip/ >/dev/null
O=$($T shell 'cd /data/local/tmp/lodos-turnip && chmod 755 turnipprobe && ./turnipprobe ./libvulkan_freedreno.so --compute 2>&1; echo RC=$?')
echo "$O" | tail -10
grep -q 'RC=0' <<<"$O" && grep -q '^COMPUTE_OK sum=1048576 ' <<<"$O" || { echo "compute failed"; exit 1; }
O2=$($T shell 'cd /data/local/tmp/lodos-turnip && ./turnipprobe ./libvulkan_freedreno.so 2>&1; echo RC=$?')
grep -q '^DEVICE_OK' <<<"$O2" || { echo "no-arg path regressed"; exit 1; }
grep -q 'COMPUTE_OK sum=1048576' docs/research/turnip-tablet.md
echo PASS
