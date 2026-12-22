#!/bin/bash
# Real GNOME Shell session on the phone (rootful Xwayland on phoc + gnome-shell --nested).
# Usage: scripts/phone-gnome-shell.sh  (no args; prints CRASH/ALIVE/JS_ERRORS)
# Needs: phone
# T248: real GNOME Shell session on the phone (rootful Xwayland on phoc + gnome-shell --nested).
# Prints CRASH=0|1, GNOME_SHELL_ALIVE=1|0, OVERVIEW_JS_ERRORS=<n>; saves docs/screens/T248-phone-gnome-shell.png.
set -u; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)" || exit 1
source orch/env.sh
PKG=org.lodos.app
OUT=docs/screens/T248-phone-gnome-shell.png
mkdir -p docs/screens
g() { adb shell "run-as $PKG sh -c '$1'" 2>/dev/null | tr -d '\r'; }

(cd android && JAVA_HOME=/usr/lib/jvm/default ./gradlew -q :app:assembleDebug) >&2 || { echo "BUILD_FAILED"; exit 1; }
adb install -r android/app/build/outputs/apk/debug/app-debug.apk >&2 || { echo "INSTALL_FAILED"; exit 1; }

# 1. GNOME Shell packages inside the guest (debug probe, apt can take minutes)
if [ -z "$(g 'test -x files/rootfs/usr/bin/gnome-shell && echo y')" ]; then
  bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" adb
  adb shell am start -W -n $PKG/.ProbeActivity -e probe gnome-shell-pkgs >&2
  done_=0
  for _ in $(seq 55); do
    L=$(adb logcat -d -s LODOS_PROBE)
    grep -q GNOME_SHELL_PKGS_FAILED <<<"$L" && { grep GNOME_SHELL_PKGS_FAILED <<<"$L" | tail -1; echo "PKGS_FAILED"; exit 1; }
    grep -q GNOME_SHELL_PKGS_DONE <<<"$L" && { done_=1; break; }
    sleep 10
  done
  [ $done_ = 1 ] || { echo "PKGS_TIMEOUT"; exit 1; }
fi

# 2. select the gnome-shell session mode (default stays phosh) and restart the app
g 'echo gnome-shell > files/session-mode'
adb shell am force-stop $PKG
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" adb
adb logcat -b crash -c
g 'rm -f files/rootfs/tmp/lodos-gnome-shell.log'
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1

# 3. wait for gnome-shell to start, then let the overview settle
for _ in $(seq 60); do
  [ -n "$(adb shell ps -A 2>/dev/null | grep -w gnome-shell)" ] && break
  sleep 3
done
sleep 45

ALIVE=0
[ -n "$(adb shell ps -A 2>/dev/null | grep -w gnome-shell)" ] && ALIVE=1
JS=$(g 'grep -c "JS ERROR" files/rootfs/tmp/lodos-gnome-shell.log 2>/dev/null || echo 0')
CRASH=0
[ -n "$(adb logcat -b crash -d 2>/dev/null | grep "$PKG")" ] && CRASH=1

scripts/lodos-screencap.sh "$OUT" || exit $?
echo "GNOME_SHELL_ALIVE=$ALIVE"
echo "OVERVIEW_JS_ERRORS=${JS:-0}"
echo "CRASH=$CRASH"
echo "SCREEN=$OUT"
echo "--- gnome-shell log tail"
g 'tail -15 files/rootfs/tmp/lodos-gnome-shell.log 2>/dev/null' >&2
