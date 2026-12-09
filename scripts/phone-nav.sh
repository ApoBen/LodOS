#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Build+install LodOS on phone, test Android back/edge-band gestures
# Usage: ./phone-nav.sh (builds APK, launches app, taps UI, captures screenshots, prints KEY=VALUE)
# Needs: phone, adb, ADB_SERIAL environment, gradle available
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Build+install LodOS on phone, test Android back/edge-band gestures
# Usage: ./phone-nav.sh (builds APK, launches app, taps UI, captures screenshots, prints KEY=VALUE)
# Needs: phone, adb, ADB_SERIAL environment, gradle available

(cd android && ./gradlew -q :app:assembleDebug) || { echo "BUILD_FAILED"; exit 1; }
adb install -r "$APK" >/dev/null || { echo "INSTALL_FAILED"; exit 1; }
adb logcat -c
adb shell am force-stop $PKG
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null
echo "waiting 55s for session boot"; sleep 55

SZ=$(adb shell wm size | grep -o '[0-9]*x[0-9]*' | tail -1)
W=${SZ%x*}; H=${SZ#*x}; : "${W:=1220}"; : "${H:=2712}"
X() { echo $(( $1 * W / 1220 )); }
Y() { echo $(( $1 * H / 2712 )); }
shot() { scripts/lodos-screencap.sh "$1" || exit $?; }
tap() { adb shell input tap "$(X $1)" "$(Y $2)"; }
swipe() { adb shell input swipe "$(X $1)" "$(Y $2)" "$(X $3)" "$(Y $4)" "$5"; }
# mean abs gray diff (0-255) of image a vs b, optional vertical region fractions y0 y1
imgdiff() {
  python3 -I -c '
import sys
from PIL import Image, ImageChops, ImageStat
a = Image.open(sys.argv[1]).convert("L"); b = Image.open(sys.argv[2]).convert("L")
y0, y1 = float(sys.argv[3]), float(sys.argv[4]); w, h = a.size
box = (0, int(h * y0), w, int(h * y1))
a = a.crop(box); b = b.crop(box)
if a.size != b.size: b = b.resize(a.size)
print(round(ImageStat.Stat(ImageChops.difference(a, b)).mean[0], 2))
' "$1" "$2" "${3:-0}" "${4:-1}"
}
gt() { awk -v a="$1" -v b="$2" 'BEGIN{exit !(a+0 > b+0)}'; }
lt() { awk -v a="$1" -v b="$2" 'BEGIN{exit !(a+0 < b+0)}'; }

OVERVIEW=0; BACK_OVERVIEW=0; ACTIVITY_ALIVE=0; FILES_CLOSED=0; TOP_PANEL=0; OSK_TOGGLE=0; CRASH=0

shot "$WORK/home.png"
# Files from home favorites, then overview
tap 153 420; sleep 15
shot "$WORK/files.png"
swipe 610 2640 610 1600 300; sleep 3
shot docs/screens/T251-overview.png
d=$(imgdiff "$WORK/files.png" docs/screens/T251-overview.png); echo "diff_overview=$d"
gt "$d" 10 && OVERVIEW=1

# return to Files via thumbnail, then Android back -> overview again (retry once if still Files)
tap 610 700; sleep 3
shot "$WORK/files2.png"
adb shell input keyevent 4; sleep 3
shot docs/screens/T251-back-overview.png
OV=docs/screens/T251-overview.png
d_ov=$(imgdiff docs/screens/T251-back-overview.png "$OV"); d_f=$(imgdiff docs/screens/T251-back-overview.png "$WORK/files2.png")
echo "diff_back_vs_overview=$d_ov diff_back_vs_files=$d_f"
if gt "$d_ov" 12 && lt "$d_f" 10; then
  adb shell input keyevent 4; sleep 3
  shot docs/screens/T251-back-overview.png
  d_ov=$(imgdiff docs/screens/T251-back-overview.png "$OV"); echo "diff_back_retry_vs_overview=$d_ov"
fi
lt "$d_ov" 12 && BACK_OVERVIEW=1
top=$(adb shell dumpsys activity activities | grep topResumedActivity)
echo "$top" | grep -q "$PKG/.DisplayActivity" && ACTIVITY_ALIVE=1

# close Files from overview: swipe its thumbnail up
shot "$WORK/overview2.png"
swipe 610 700 610 100 400; sleep 3
shot "$WORK/closed.png"
d=$(imgdiff "$WORK/overview2.png" "$WORK/closed.png" 0.08 0.45); echo "diff_close=$d"
gt "$d" 10 && FILES_CLOSED=1
# back to home from overview (toggle)
adb shell input keyevent 4; sleep 3

# top panel via edge-band swipe starting 60px from top
swipe 610 60 610 1400 400; sleep 3
shot "$WORK/top.png"
d=$(imgdiff "$WORK/home.png" "$WORK/top.png"); echo "diff_top=$d"
gt "$d" 10 && TOP_PANEL=1
swipe 610 2640 610 1200 300; sleep 2

# OSK toggle: fresh session (top panel can stay open), open Console, keyboard should show; Android back hides it
adb shell am force-stop $PKG; adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null; sleep 55
tap 762 418; sleep 15
tap 610 1200; sleep 4  # focus terminal -> squeekboard shows
echo "osk_file_before_back=$(adb shell run-as $PKG cat files/run/osk-visible 2>/dev/null | tr -d '\r')"
shot "$WORK/kb_on.png"
adb shell input keyevent 4; sleep 4
echo "osk_file_after_back=$(adb shell run-as $PKG cat files/run/osk-visible 2>/dev/null | tr -d '\r')"
shot "$WORK/kb_off.png"
d=$(imgdiff "$WORK/kb_on.png" "$WORK/kb_off.png" 0.6 1); echo "diff_osk_bottom=$d"
o=$(imgdiff "$WORK/kb_off.png" docs/screens/T251-overview.png); echo "diff_osk_vs_overview=$o"
gt "$d" 10 && gt "$o" 15 && OSK_TOGGLE=1

# crash buffer
crash=$(adb logcat -b crash -d | grep -c "$PKG" || true)
[ "${crash:-0}" -gt 0 ] && CRASH=1

echo "OVERVIEW=$OVERVIEW"
echo "BACK_OVERVIEW=$BACK_OVERVIEW"
echo "ACTIVITY_ALIVE=$ACTIVITY_ALIVE"
echo "FILES_CLOSED=$FILES_CLOSED"
echo "TOP_PANEL=$TOP_PANEL"
echo "OSK_TOGGLE=$OSK_TOGGLE"
echo "CRASH=$CRASH"
