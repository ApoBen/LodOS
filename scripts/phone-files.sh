#!/usr/bin/env bash
# Files app usable on phone: Turkish home dirs, /sdcard links, touch scroll, long-press menu.
# Usage: scripts/phone-files.sh  (env: SCROLL_FILES; ANDROID_HOME/JAVA_HOME optional)
# Needs: phone
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T254: Files usable on the phone: Turkish home dirs linked to /sdcard, touch scroll, long-press menu.
# Touches only org.lodos.app and its private rootfs (+ scratch under build/phone-files). Prints KEY=VALUE checks.
set -u; export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1
[ -f orch/env.sh ] && source orch/env.sh
export ANDROID_HOME="${ANDROID_HOME:-$HOME/development/android}"
export JAVA_HOME="${JAVA_HOME:-/usr/lib/jvm/default}"
PKG=org.lodos.app
WORK="$ROOT/build/phone-files"; mkdir -p "$WORK" docs/screens
APK="$ROOT/android/app/build/outputs/apk/debug/app-debug.apk"
SCROLL_FILES=40

(cd android && ./gradlew -q :app:assembleDebug) || { echo "BUILD_FAILED"; exit 1; }
adb install -r "$APK" || { echo "INSTALL_FAILED"; exit 1; }
# $1 goes to the app-uid shell as one single-quoted word (no local expansion); no single quotes inside
RUN() { adb shell "run-as $PKG sh -c '$1'" | tr -d '\r'; return "${PIPESTATUS[0]}"; }

# Guest rootfs + desktop packages/apps via the debug probe activity (idempotent: skipped when present)
bash scripts/phone-app-rootfs.sh >"$WORK/rootfs.log" 2>&1 || { tail -20 "$WORK/rootfs.log"; echo "ROOTFS_FAILED"; exit 1; }
probe() { # mode done-marker timeout-s
  bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" adb; adb shell am start -W -n $PKG/.ProbeActivity -e probe "$1" >/dev/null
  for _ in $(seq 1 $(( $3 / 2 ))); do
    out=$(adb logcat -d -s LODOS_PROBE)
    grep -q "$2" <<<"$out" && return 0
    grep -q FAILED <<<"$out" && { tail -5 <<<"$out"; return 1; }
    sleep 2
  done
  return 1
}
RUN 'test -x files/rootfs/usr/bin/phoc' >/dev/null || probe desktop-packages DESKTOP_PACKAGES_DONE 1800 || { echo "DESKTOP_PACKAGES_FAILED"; exit 1; }
RUN 'test -x files/rootfs/usr/bin/nautilus && test -x files/rootfs/usr/bin/gnome-control-center && grep -qx 2 files/rootfs/var/lib/lodos/desktop-apps.stamp 2>/dev/null' >/dev/null || probe desktop-apps DESKTOP_APPS_DONE 1800 || { echo "DESKTOP_APPS_FAILED"; exit 1; }

# Storage: the /sdcard bind needs All-files access for this debug app (appops = same grant as the settings toggle)
adb shell appops set $PKG MANAGE_EXTERNAL_STORAGE allow >/dev/null 2>&1 || true

# Fresh session from the launcher; poll for phosh instead of a fixed sleep
adb shell am force-stop $PKG; bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" adb
# scroll fixture: 40 empty files in guest home so the Home list overflows (removed at the end)
RUN "mkdir -p files/rootfs/root; i=0; while [ \$i -lt $SCROLL_FILES ]; do : > files/rootfs/root/t254-scroll-\$i; i=\$((i+1)); done"
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null
for _ in $(seq 1 60); do
  adb shell 'ps -A -o NAME' | tr -d '\r' | grep -qE '(^|/)phosh([[:space:]]|$)' && break
  sleep 3
done
sleep 15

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

# Files from the home favorites (first favorite = Nautilus, see GuestSessionService favs)
tap 153 420; sleep 12
shot docs/screens/T254-files-home.png
shot "$WORK/home.png"

# HOME_DIRS: visible entries (dirs or links) in guest /root; SDCARD_LINK: a link into /sdcard exists
n=$(RUN 'n=0; for e in files/rootfs/root/*; do if [ -e "$e" ] || [ -L "$e" ]; then n=$((n+1)); fi; done; echo $n' | tail -1)
echo "HOME_DIRS=${n:-0}"
links=$(RUN 'for e in files/rootfs/root/*; do [ -L "$e" ] && readlink "$e"; done')
echo "$links" | grep -q '^/sdcard/Download$' && SDCARD_LINK=1 || SDCARD_LINK=0
echo "SDCARD_LINK=$SDCARD_LINK"

# SCROLL: a one-finger drag over the Home list must move the content
swipe 610 2000 610 700 300; sleep 2
shot "$WORK/scrolled.png"
d=$(imgdiff "$WORK/home.png" "$WORK/scrolled.png" 0.15 0.95); echo "diff_scroll=$d"
gt "$d" 10 && SCROLL=1 || SCROLL=0
echo "SCROLL=$SCROLL"

# LONGPRESS_MENU: press and hold on a row (same point, 900 ms) -> popover menu appears
swipe 610 1400 610 1400 900; sleep 2
shot "$WORK/longpress.png"
d=$(imgdiff "$WORK/scrolled.png" "$WORK/longpress.png" 0.15 0.95); echo "diff_longpress=$d"
gt "$d" 10 && LONGPRESS_MENU=1 || LONGPRESS_MENU=0
echo "LONGPRESS_MENU=$LONGPRESS_MENU"
adb shell input keyevent 111; sleep 1

# cleanup fixture (our own guest home only, never /sdcard)
RUN 'rm -f files/rootfs/root/t254-scroll-*'

crash=$(adb logcat -b crash -d | grep -c "$PKG" || true)
[ "${crash:-0}" -gt 0 ] && CRASH=1 || CRASH=0
echo "CRASH=$CRASH"
