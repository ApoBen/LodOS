#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
# resource marker: runs gradlew (APK build) -> gradle lane; uses adb -> phone lane
adb get-state >/dev/null 2>&1 || { echo "no phone"; exit 1; }
test -s scripts/phone-app-desktop-test.sh
adb shell am force-stop org.lodos.app || true
timeout 25m bash scripts/phone-app-desktop-test.sh 2>&1 | tee /tmp/T103.run.log
grep -q 'PHONE_APP_DESKTOP READY' /tmp/T103.run.log
sleep 3
ps=$(adb shell 'ps -A -o USER,NAME')
echo "$ps" | grep -E '^u0_a[0-9]+ +phoc' || { echo "phoc not running as app uid"; echo "$ps" | grep -E 'pho|proot' ; exit 1; }
echo "$ps" | grep -E '^u0_a[0-9]+ +phosh' || { echo "phosh not running as app uid"; exit 1; }
scripts/lodos-screencap.sh /tmp/T103.live.png
python3 -I - <<'PY'
from PIL import Image, ImageStat
im=Image.open('/tmp/T103.live.png').convert('L')
st=ImageStat.Stat(im); print('live stddev=%.1f'%st.stddev[0])
assert st.stddev[0]>8, 'screen uniform (black/blank)'
im2=Image.open('docs/screens/T103-app-phosh.png'); assert im2.size[0]>=400
PY
adb shell am force-stop org.lodos.app
sleep 3
adb shell 'ps -A -o USER,NAME' | grep -E '^u0_a[0-9]+ +(phoc|phosh|proot|lodos)' && { echo leftover; exit 1; }
cd android && timeout 15m ./gradlew -q :app:testDebugUnitTest >/tmp/T103.jvm.log 2>&1 || { tail -30 /tmp/T103.jvm.log; exit 1; }
echo PASS
