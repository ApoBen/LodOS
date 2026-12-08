#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
T=native/vk-bridge/test
for w in vkWaitSemaphores vkGetSemaphoreCounterValue vkQueueWaitIdle vkDeviceWaitIdle vkWaitForFences vkInvalidateMappedMemoryRanges; do grep -q "$w" $T/host_mapsync.c || { echo "missing $w"; exit 1; }; done
timeout 15m bash $T/host_mapsync.sh >/tmp/T119.log 2>&1 || { tail -30 /tmp/T119.log; exit 1; }
grep -E 'mapsync mode=' /tmp/T119.log
[ "$(grep -cE 'mapsync mode=[a-e] inv=[01] ok' /tmp/T119.log)" -ge 10 ] || { echo "modes not all ok"; exit 1; }
grep -q 'BAD' /tmp/T119.log && exit 1
tail -3 /tmp/T119.log | grep -q 'VKB mapsync ok modes=10'
# regression: existing compute e2e still ok
timeout 10m bash $T/host_compute.sh >/tmp/T119.c.log 2>&1 || { tail -20 /tmp/T119.c.log; exit 1; }
grep -q 'VKB host compute ok' /tmp/T119.c.log
pgrep -f '[v]kb_server' && { echo leftover; exit 1; }
echo PASS
