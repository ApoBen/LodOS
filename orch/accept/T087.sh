#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
# resource marker: phone-audio-test.sh runs gradlew (APK build) -> gradle lane
adb get-state >/dev/null 2>&1 || { echo "no phone"; exit 1; }
timeout 20m bash scripts/phone-audio-test.sh 2>&1 | tee /tmp/T087.log
grep -q 'AUDIO_TRACK_ACTIVE' /tmp/T087.log
grep -q 'PHONE_AUDIO PASS' /tmp/T087.log
test -s /tmp/T087.dumpsys
grep -qi 'org.lodos.app\|lodos' /tmp/T087.dumpsys || { echo "dumpsys lacks lodos"; exit 1; }
adb shell 'ps -A' | grep -E '[l]odos-audio|[l]iblodos_audio|[p]root' && { echo leftover; exit 1; }
echo PASS
