#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
# resource marker: runs gradlew (APK build) -> gradle lane; uses adb -> phone lane
adb get-state >/dev/null 2>&1 || { echo "no phone"; exit 1; }
adb shell input keyevent KEYCODE_WAKEUP || true
adb shell dumpsys window | grep -q "isKeyguardShowing=true" && { echo "PHONE_LOCKED: Android keyguard showing; user must unlock (not an implementer bug)"; exit 1; }
test -s scripts/phone-launcher-desktop-test.sh
! grep -qE 'session\.START|startservice|start-foreground-service' scripts/phone-launcher-desktop-test.sh
adb shell am force-stop org.lodos.app || true
timeout 25m bash scripts/phone-launcher-desktop-test.sh 2>&1 | tee /tmp/T110.run.log
grep -q 'PHONE_LAUNCHER_DESKTOP READY' /tmp/T110.run.log
sleep 3
ps=$(adb shell 'ps -A -o USER,NAME')
echo "$ps" | grep -E '^u0_a[0-9]+ +phoc' || { echo "phoc not app uid"; exit 1; }
echo "$ps" | grep -E '^u0_a[0-9]+ +phosh' || { echo "phosh not app uid"; exit 1; }
scripts/lodos-screencap.sh /tmp/T110.a.png
adb shell dumpsys window | grep -q "isKeyguardShowing=true" && { echo "PHONE_LOCKED before swipe"; exit 1; }
H=$(adb shell wm size | tr -d "\r" | awk -F"[x ]" '/Physical/{print $NF}'); W=$(adb shell wm size | tr -d "\r" | awk -F"[ x]" '/Physical/{print $(NF-1)}')
[ -n "$H" ] || H=2712; [ -n "$W" ] || W=1220
echo "display ${W}x${H}"
adb shell input swipe $((W/2)) $((H-40)) $((W/2)) $((H/3)) 300
sleep 3
scripts/lodos-screencap.sh /tmp/T110.b.png
python3 -I - <<'PY'
from PIL import Image, ImageStat, ImageChops
a=Image.open('/tmp/T110.a.png').convert('L'); b=Image.open('/tmp/T110.b.png').convert('L')
s=ImageStat.Stat(a).stddev[0]; print('stddev=%.1f'%s); assert s>8, 'blank screen'
d=ImageStat.Stat(ImageChops.difference(a,b)).mean[0]; print('swipe diff=%.2f'%d); assert d>2, 'swipe did not change screen'
assert Image.open('docs/screens/T110-launcher-phosh.png').size[0]>=400
PY
adb shell am force-stop org.lodos.app
sleep 3
adb shell 'ps -A -o USER,NAME' | grep -E '^u0_a[0-9]+ +(phoc|phosh|proot|lodos)' && { echo leftover; exit 1; }
echo PASS
