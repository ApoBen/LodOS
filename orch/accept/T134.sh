#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS/native/vk-bridge
source ../../orch/env.sh
timeout 20m bash test/host_syncfd.sh >/tmp/T134.sync.log 2>&1 || { tail -30 /tmp/T134.sync.log; exit 1; }
grep -q 'VKB syncfd ok' /tmp/T134.sync.log
timeout 20m bash test/host_zink.sh >/tmp/T134.zink.log 2>&1 || { tail -30 /tmp/T134.zink.log; exit 1; }
grep -q 'VKB zink triangle ok' /tmp/T134.zink.log
m=$(grep -Eo 'gdpa_misses=[0-9]+' /tmp/T134.zink.log | tail -1 | cut -d= -f2)
echo "gdpa_misses=$m"
[ -n "$m" ] && [ "$m" -le 20 ]
timeout 10m bash test/desc_template_test.sh >/tmp/T134.dt.log 2>&1 || { tail -20 /tmp/T134.dt.log; exit 1; }
grep -q 'GDPA gaps after T134' ../../docs/research/S1-gpu-bridge.md
echo PASS
