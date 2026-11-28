#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
O=$(timeout 60m bash scripts/phone-guest-panvk.sh 2>&1) || { echo "$O" | tail -30; echo "script rc!=0"; exit 1; }
grep -E '^(RENDERER|BENCH)|deviceName|driverName' <<<"$O" || true
grep -qiE 'deviceName *= *.*(mali|immortalis|panvk|g7[0-9]0)' <<<"$O" || { echo "vulkaninfo: no Mali device"; echo "$O" | tail -20; exit 1; }
grep -qiE '^RENDERER .*zink.*(mali|immortalis|panvk)' <<<"$O" || { echo "GL renderer not zink on PanVK"; exit 1; }
! grep -qiE 'llvmpipe|lavapipe|softpipe|swiftshader' <<<"$O" || { echo sw; exit 1; }
grep -qE '^BENCH frames=[0-9]+' <<<"$O" || { echo "no BENCH"; exit 1; }
test -s docs/research/panvk-kbase.md
echo PASS
