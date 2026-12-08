#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS/native/vk-bridge
source ../../orch/env.sh
timeout 20m bash test/host_syncfd.sh >/tmp/T118.sync.log 2>&1 || { tail -30 /tmp/T118.sync.log; exit 1; }
grep -q 'VKB syncfd ok' /tmp/T118.sync.log
timeout 20m bash test/host_zink.sh >/tmp/T118.zink.log 2>&1 || { tail -30 /tmp/T118.zink.log; exit 1; }
grep -q 'VKB zink triangle ok' /tmp/T118.zink.log
m=$(grep -Eo 'gdpa_misses=[0-9]+' /tmp/T118.zink.log | tail -1 | cut -d= -f2)
echo "gdpa_misses=$m"
[ -n "$m" ] && [ "$m" -le 180 ]
timeout 10m bash test/desc_template_test.sh >/tmp/T118.dt.log 2>&1 || { tail -20 /tmp/T118.dt.log; exit 1; }
grep -q 'GDPA gaps after T118' ../../docs/research/S1-gpu-bridge.md
echo PASS
