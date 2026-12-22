#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: T478 Linux app -> Android pinned shortcut: guest desktop entry for a Steam game, pin a guest app
# (lodos-pin-android -> dynamic shortcut), simulate the shortcut tap (LinuxAppActivity), check native look.
# Usage: bash scripts/phone-shortcut-test.sh   (env: ANDROID_SERIAL)
# Needs: phone
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh

PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
APP_ID=org.gnome.Calculator.desktop
APP_NAME=Calculator
GAME_ID=214490
GAME_NAME=Alien
SHOT=screens/T478-native.png
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )

cleanup() {
  set +e
  "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

fail() { echo "FAIL: $*" >&2; exit 1; }

# 1. Build + install APK, boot the desktop session (same boot as phone-gamecenter-test.sh), push guest files.
(cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug </dev/null) 2>&1 \
  | grep -E 'e: |error' | head -20 || true
[[ -f "$APK" ]] || fail "APK missing after build"
"${ADB[@]}" install -r "$APK" >/dev/null || fail "apk install"

dump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$dump" | head -1)
if [[ -z "$nlib" ]]; then code=$(sed -n 's/.*codePath=//p' <<<"$dump" | head -1); nlib="$code/lib"; fi
nlib="$nlib/arm64"
base=/data/user/0/$PKG
rfs=$base/files/rootfs; shm=$base/files/shm; run=$base/files/run; display=$base/files/display
proot="$nlib/libproot.so"; loader="$nlib/libproot_loader.so"

run_in_guest() {
  local b64
  b64=$(printf '%s' "$1" | base64 -w0)
  "${ADB[@]}" shell "run-as $PKG sh -c \"PROOT_TMP_DIR=$base/cache/proot-tmp PROOT_LOADER=$loader $proot -r $rfs --link2symlink --sysvipc -i 1000:1000 -b /dev -b $shm:/dev/shm -b /proc -b /sys -b $run:/run/lodos -b $display:/run/lodos-host -w /home/lodos /usr/bin/env HOME=/home/lodos USER=lodos LOGNAME=lodos PATH=/usr/local/bin:/usr/bin:/bin XDG_DATA_DIRS=/usr/local/share:/usr/share XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/lodos/session_bus GTK_A11Y=none NO_AT_BRIDGE=1 GIO_USE_VFS=local GDK_DEBUG=no-portals GTK_USE_PORTAL=0 GSK_RENDERER=cairo /bin/sh -c 'echo $b64 | base64 -d | /bin/sh'\"" | tr -d '\r'
}

top_activity() {
  "${ADB[@]}" shell "dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity=|mResumedActivity:' | head -1" | tr -d '\r'
}

"${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start -W -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -n "$PKG/.MainActivity" >/dev/null

desk_ok=0
deadline=$(( $(date +%s) + 90 ))
while (( $(date +%s) <= deadline )); do
  TOP=$(top_activity)
  if grep -q 'BlackActivity' <<<"$TOP"; then
    "${ADB[@]}" shell am start -n "$PKG/.DisplayActivity" --es client session >/dev/null 2>&1 || true
    sleep 1
    continue
  fi
  if [[ "$TOP" == *"$PKG/.DisplayActivity"* ]] && \
     grep -E '(^|/)phosh([[:space:]]|$)' >/dev/null <<<"$("${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r')" && \
     "${ADB[@]}" shell "run-as $PKG test -S files/run/game-launch.sock" >/dev/null 2>&1; then
    desk_ok=1
    break
  fi
  sleep 2
done
[[ "$desk_ok" -eq 1 ]] || {
  "${ADB[@]}" shell "run-as $PKG tail -20 files/rootfs/tmp/lodos-desk/init.log" >&2 || true
  fail "desktop session not up within 90s (top=$TOP)"
}

# Push the current guest Game Center + pin helper (install-gamecenter.sh layout, no APK rebuild needed).
"${ADB[@]}" shell "run-as $PKG mkdir -p files/rootfs/opt/lodos-gamecenter/lodos_gamecenter"
for f in guest/gamecenter/lodos_gamecenter/*.py; do
  "${ADB[@]}" shell "run-as $PKG sh -c 'cat > files/rootfs/opt/lodos-gamecenter/lodos_gamecenter/$(basename "$f")'" < "$f"
done
for f in lodos-gamecenter lodos-launch-game lodos-pin-android; do
  "${ADB[@]}" shell "run-as $PKG sh -c 'cat > files/rootfs/usr/local/bin/$f && chmod 755 files/rootfs/usr/local/bin/$f'" < "guest/gamecenter/$f"
done
echo "SESSION_UP=1"

# 2. Steam game desktop entry in the guest user's applications dir.
run_in_guest "python3 -c '
import os, sys
from pathlib import Path
sys.path.insert(0, \"/opt/lodos-gamecenter\")
from lodos_gamecenter.desktop_entry import write_game_desktop_entry
from lodos_gamecenter.store import GameRecord
p = write_game_desktop_entry(GameRecord(id=\"$GAME_ID\", name=\"$GAME_NAME\", exe=\"steam\", steam_appid=$GAME_ID), Path(os.path.expanduser(\"~/.local/share/applications\")))
print(p)
' 2>&1 | tail -3" || true
de_ok=0
if run_in_guest "test -f \$HOME/.local/share/applications/lodos-game-$GAME_ID.desktop && echo DE_PRESENT" | grep -q '^DE_PRESENT$'; then de_ok=1; fi
echo "DESKTOP_ENTRY=$de_ok"
[[ "$de_ok" -eq 1 ]] || fail "desktop entry not written"

# 3. Pin a guest app (org.gnome.Calculator) through the host bridge.
pin_out=$(run_in_guest "lodos-pin-android $APP_ID 2>&1" || true)
echo "$pin_out" | grep -E 'PIN_(OK|FAIL)' | head -2
pin_ok=0; grep -q '^PIN_OK ' <<<"$pin_out" && pin_ok=1
[[ "$pin_ok" -eq 1 ]] || fail "lodos-pin-android did not return PIN_OK"

sc_out=$("${ADB[@]}" shell dumpsys shortcut | tr -d '\r')
pkg_block=$(awk '/Package: org.lodos.app/{f=1;next} /Package: /{f=0} f' <<<"$sc_out")
sc_line=$(grep -F "linux-$APP_ID" <<<"$pkg_block" | head -1 || true)
[[ -n "$sc_line" ]] || fail "shortcut linux-$APP_ID not in dumpsys shortcut (org.lodos.app)"
echo "ANDROID_PIN=1"
# Pinned = user accepted the confirm dialog (not done here); dynamic-only shortcuts show [Dynamic] without [Pinned].
pinned=0
grep -q '\[Pinned\]' <<<"$pkg_block" && grep -A3 -F "linux-$APP_ID" <<<"$pkg_block" | grep -q 'Pinned' && pinned=1
echo "ANDROID_PIN_PINNED=$pinned"

# 4. Simulate the shortcut tap: fresh LinuxAppActivity task with the same extras the pinned intent carries.
"${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start -n "$PKG/.LinuxAppActivity" -a android.intent.action.VIEW \
  -d "lodos-app:linux-$APP_ID" --es desktop_id "$APP_ID" --es app_name "$APP_NAME" >/dev/null \
  || fail "am start LinuxAppActivity"

launch_ok=0; start_seen=0; commit_seen=0; proc_alive=0
deadline=$(( $(date +%s) + 90 ))
while (( $(date +%s) <= deadline )); do
  LOG=$("${ADB[@]}" logcat -d 2>/dev/null | tr -d '\r' | grep -E 'LINUX_APP_START|lodos-wl: new xdg_toplevel|LODOS_WL_STATS' || true)
  grep -q 'LINUX_APP_START' <<<"$LOG" && start_seen=1
  grep -q 'lodos-wl: new xdg_toplevel' <<<"$LOG" && grep -Eq 'LODOS_WL_STATS.* (shm|dmabuf)=[1-9]' <<<"$LOG" && commit_seen=1
  if [[ "$start_seen" -eq 1 && "$commit_seen" -eq 1 ]]; then
    run_in_guest "pgrep -fl calculator >/dev/null 2>&1 || pgrep -fl gtk-launch >/dev/null" >/dev/null 2>&1 && proc_alive=1
    if [[ "$proc_alive" -eq 1 ]]; then launch_ok=1; break; fi
  fi
  sleep 3
done
echo "LINUX_APP_START=$start_seen COMMIT=$commit_seen APP_PROC=$proc_alive"
[[ "$launch_ok" -eq 1 ]] || {
  "${ADB[@]}" logcat -d -s LODOS_DISPLAY 2>/dev/null | tr -d '\r' | tail -8 | cut -c1-200 >&2 || true
  fail "shortcut tap did not start the app (see logcat above)"
}
echo "PIN_LAUNCH_OK=1"

# 5. Native look: LinuxAppActivity must be in front, no Phosh session in the guest.
mkdir -p "$(dirname "$SHOT")"
rm -f "$SHOT"
scripts/lodos-screencap.sh "$SHOT" || fail "screencap refused or failed (exit $?)"
[[ -s "$SHOT" ]] || fail "screenshot empty"
rec=$("${ADB[@]}" shell dumpsys activity recents | tr -d '\r' | grep -E 'LinuxAppActivity|realActivity' | head -5 || true)
rec_ok=0
grep -q 'LinuxAppActivity' <<<"$rec" && rec_ok=1
phosh_running=0
"${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r' | grep -E '(^|/)(phosh|phoc)([[:space:]]|$)' >/dev/null && phosh_running=1
echo "RECENTS_LINUX_APP=$rec_ok PHOSH_RUNNING=$phosh_running"
nat=0
[[ "$rec_ok" -eq 1 && "$phosh_running" -eq 0 ]] && nat=1
echo "NATIVE_LOOK=$nat"
[[ "$nat" -eq 1 ]] || fail "native look check (recents=$rec_ok phosh=$phosh_running)"
echo "SHOT=$SHOT"
