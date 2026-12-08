#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
# resource marker: runs gradlew (APK build) -> gradle lane; uses adb -> phone lane
adb get-state >/dev/null 2>&1 || { echo "no phone"; exit 1; }
test -s tests/guest/input-probe.c
rm -f /tmp/T094.log
timeout 20m bash scripts/phone-input-test.sh 2>&1 | tee /tmp/T094.run.log
grep -qE 'LODOS_INPUT_RX type=(touch|pointer)' /tmp/T094.log || { echo "no touch/pointer rx"; exit 1; }
grep -qE 'LODOS_INPUT_RX type=key' /tmp/T094.log || { echo "no key rx"; exit 1; }
grep -q 'PHONE_INPUT PASS' /tmp/T094.run.log
adb shell 'ps -A' | grep -E '[p]root|[i]nput-probe' && { echo leftover; exit 1; }
echo PASS
