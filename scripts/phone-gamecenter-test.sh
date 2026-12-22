#!/usr/bin/env bash
# Desktop boot -> Game Center (GTK4/libadwaita) -> bridge -> Hades in GameActivity.
# Usage: scripts/phone-gamecenter-test.sh  (env: HADES_EXE required; ANDROID_SERIAL)
# Needs: phone
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T447: Direct desktop boot -> Game Center (GTK4/libadwaita) in phosh -> bridge -> Hades in GameActivity.
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh

: "${HADES_EXE:?set HADES_EXE in orch/local/env}"
PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
REMOTE_DIR=/data/local/tmp/lodos/T447
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
TMPDIR=$(mktemp -d)
LOG_PID=

# The test needs an empty Game Center config; the user's own one is set aside and put back.
CONF=files/rootfs/home/lodos/.config/lodos-gamecenter
restore_config() {
  "${ADB[@]}" shell "run-as $PKG sh -c 'if [ -d $CONF.user ]; then rm -rf $CONF && mv $CONF.user $CONF; fi'"
}

cleanup() {
  set +e
  [[ -n "$LOG_PID" ]] && kill "$LOG_PID" 2>/dev/null || true
  rm -rf "$TMPDIR"
  "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
  restore_config
}
trap cleanup EXIT INT TERM

mkdir -p docs/screens "$TMPDIR"

# 1. Keep liblodos_wl.so and APK up to date.
JNI_WL=android/app/src/main/jniLibs/arm64-v8a/liblodos_wl.so
if [[ ! -f "$JNI_WL" ]] || [[ -n "$(find native/lodos-wl/src native/lodos-wl/Cargo.toml -newer "$JNI_WL" 2>/dev/null)" ]]; then
  bash scripts/build-rs.sh native/lodos-wl
  install -m 755 build/rs/arm64/liblodos_wl.so "$JNI_WL"
fi

(cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug </dev/null)
"${ADB[@]}" install -r "$APK" >/dev/null

# 2. Ensure Proton 11 + GameNative Vulkan wrapper + /sdcard permission are ready.
if ! "${ADB[@]}" shell run-as "$PKG" test -x files/gn/imagefs/opt/wine/bin/wine || \
   ! "${ADB[@]}" shell run-as "$PKG" test -f files/gn/imagefs/usr/share/vulkan/icd.d/wrapper_icd.aarch64.json; then
  STAGE=build/T440/stage
  [[ -x "$STAGE/wine/lib/wine/aarch64-unix/wine" && -f "$STAGE/imagefs/home/xuser/.wine/system.reg" ]] || {
    echo 'Proton 11 stage missing; run scripts/phone-winlator.sh first' >&2
    exit 1
  }
  tar -C "$STAGE" --exclude='./imagefs/usr/lib/libc.so' --exclude='./imagefs/usr/lib/libdl.so' --exclude='./imagefs/usr/lib/libm.so' \
    --exclude='./imagefs/home/xuser/.wine/dosdevices/c:' --exclude='./imagefs/home/xuser/.wine/dosdevices/d:' \
    --exclude='./imagefs/home/xuser/.wine/dosdevices/e:' --exclude='./imagefs/home/xuser/.wine/dosdevices/z:' -cf - . \
    | "${ADB[@]}" shell "run-as $PKG sh -c 'mkdir -p files/gn && tar -C files/gn -xf - && rm -f files/gn/imagefs/usr/lib/libc.so files/gn/imagefs/usr/lib/libdl.so files/gn/imagefs/usr/lib/libm.so files/gn/imagefs/home/xuser/.wine/dosdevices/c: files/gn/imagefs/home/xuser/.wine/dosdevices/d: files/gn/imagefs/home/xuser/.wine/dosdevices/e: files/gn/imagefs/home/xuser/.wine/dosdevices/z: && ln -s /system/lib64/libc.so files/gn/imagefs/usr/lib/libc.so && ln -s /system/lib64/libdl.so files/gn/imagefs/usr/lib/libdl.so && ln -s /system/lib64/libm.so files/gn/imagefs/usr/lib/libm.so && mkdir -p files/gn/imagefs/home/xuser/.wine/drive_d files/gn/imagefs/home/xuser/.wine/drive_e && ln -s ../drive_c files/gn/imagefs/home/xuser/.wine/dosdevices/c: && ln -s ../drive_d files/gn/imagefs/home/xuser/.wine/dosdevices/d: && ln -s ../drive_e files/gn/imagefs/home/xuser/.wine/dosdevices/e: && ln -sfn / files/gn/imagefs/home/xuser/.wine/dosdevices/z:'"
fi

"${ADB[@]}" shell appops set "$PKG" MANAGE_EXTERNAL_STORAGE allow >/dev/null 2>&1 || true

# 3. Ensure guest GTK4/libadwaita PyGObject packages are installed via ProbeActivity desktop-apps.
"${ADB[@]}" shell "run-as $PKG test -x files/rootfs/usr/bin/phoc" || { echo 'guest rootfs missing phoc' >&2; exit 1; }
if ! "${ADB[@]}" shell "run-as $PKG grep -q '^Package: python3-gi$' files/rootfs/var/lib/dpkg/status && run-as $PKG grep -q '^Package: gir1.2-adw-1$' files/rootfs/var/lib/dpkg/status && run-as $PKG grep -q '^Package: gir1.2-gtk-4.0$' files/rootfs/var/lib/dpkg/status" >/dev/null 2>&1; then
  bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
  "${ADB[@]}" shell am start -W -n "$PKG/.ProbeActivity" -e probe desktop-apps >/dev/null
  probe_ok=0
  for _ in $(seq 1 300); do
    p_log=$("${ADB[@]}" logcat -d -s LODOS_PROBE | tr -d '\r' || true)
    if grep -q 'DESKTOP_APPS_DONE' <<<"$p_log"; then
      probe_ok=1
      break
    fi
    if grep -q 'DESKTOP_APPS_FAILED' <<<"$p_log"; then
      tail -20 <<<"$p_log" >&2
      echo 'desktop-apps probe failed' >&2
      exit 1
    fi
    sleep 2
  done
  [[ "$probe_ok" -eq 1 ]] || { echo 'desktop-apps probe timed out' >&2; exit 1; }
fi

top_activity() {
  "${ADB[@]}" shell "dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity=|mResumedActivity:' | head -1" | tr -d '\r'
}

max_window_luma() {
  python3 - "$1" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("L")
w, h = im.size
print(im.crop((0, h // 12, w, h * 11 // 12)).getextrema()[1])
PY
}

max_center_luma() {
  python3 - "$1" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("L")
w, h = im.size
print(im.crop((w * 3 // 8, h * 3 // 8, w * 5 // 8, h * 5 // 8)).getextrema()[1])
PY
}

mean_img_diff() {
  python3 - "$1" "$2" <<'PY'
import sys
from PIL import Image, ImageChops, ImageStat
a = Image.open(sys.argv[1]).convert("L")
b = Image.open(sys.argv[2]).convert("L")
if a.size != b.size:
    b = b.resize(a.size)
print(f"{ImageStat.Stat(ImageChops.difference(a, b)).mean[0]:.2f}")
PY
}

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
  "${ADB[@]}" shell "run-as $PKG sh -c \"PROOT_TMP_DIR=$base/cache/proot-tmp PROOT_LOADER=$loader $proot -r $rfs --link2symlink --sysvipc -i 1000:1000 -b /dev -b $shm:/dev/shm -b /proc -b /sys -b $run:/run/lodos -b $display:/run/lodos-host -w /home/lodos /usr/bin/env HOME=/home/lodos USER=lodos LOGNAME=lodos PATH=/usr/local/bin:/usr/bin:/bin XDG_DATA_DIRS=/usr/local/share:/usr/share XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/lodos/session_bus GTK_A11Y=none NO_AT_BRIDGE=1 GIO_USE_VFS=local GDK_DEBUG=no-portals GTK_USE_PORTAL=0 ADW_DEBUG_COLOR_SCHEME=prefer-dark GSK_RENDERER=cairo /bin/sh -c 'echo $b64 | base64 -d | /bin/sh'\""
}

"${ADB[@]}" shell mkdir -p "$REMOTE_DIR"
"${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
# Clear previous Game Center config before desktop boot so runtime pre-seeding runs cleanly.
restore_config # left over from an interrupted run
"${ADB[@]}" shell "run-as $PKG sh -c 'if [ -d $CONF ]; then mv $CONF $CONF.user; fi'"
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"

# 4. Launch app via launcher intent -> must auto-route straight to DisplayActivity (desktop).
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
    sc_rc=0
    scripts/lodos-screencap.sh "$TMPDIR/desktop.png" || sc_rc=$?
    [[ "$sc_rc" -eq 3 ]] && exit 3
    if [[ "$sc_rc" -eq 0 ]]; then
      luma=$(max_center_luma "$TMPDIR/desktop.png")
      if (( luma > 40 )); then
        desk_ok=1
        break
      fi
    fi
  fi
  sleep 2
done
[[ "$desk_ok" -eq 1 ]] || {
  "${ADB[@]}" shell "run-as $PKG tail -40 files/rootfs/tmp/lodos-desk/init.log" >&2 || true
  echo "Direct desktop launch did not render within 90s (top=$TOP)" >&2
  exit 1
}
sleep 2
scripts/lodos-screencap.sh "$TMPDIR/desktop.png"
cp "$TMPDIR/desktop.png" docs/screens/T447-appgrid.png
run_in_guest 'python3 -c "import gi; gi.require_version(\"Gdk\",\"4.0\"); gi.require_version(\"Gtk\",\"4.0\"); from gi.repository import Gdk, Gtk; Gtk.init(); t=Gtk.IconTheme.get_for_display(Gdk.Display.get_default()); assert t.has_icon(\"org.lodos.GameCenter\"); p=t.lookup_icon(\"org.lodos.GameCenter\",None,64,1,Gtk.TextDirection.NONE,0); f=p.get_file(); assert f and \"org.lodos.GameCenter.svg\" in (f.get_path() or \"\"), f" >/dev/null'
DESKTOP_DIRECT=1

# 5. Launch Game Center via gtk-launch inside the guest and capture screenshot.
run_in_guest "gtk-launch org.lodos.GameCenter </dev/null >/tmp/lodos-gc.log 2>&1" >/dev/null 2>&1 &

gc_ok=0
for _ in $(seq 1 30); do
  sleep 1
  if grep -E 'lodos-gamecenter|lodos_gamecenter|python3' >/dev/null <<<"$("${ADB[@]}" shell "ps -ef" | tr -d '\r')"; then
    sc_rc=0
    scripts/lodos-screencap.sh docs/screens/T447-gamecenter.png || sc_rc=$?
    [[ "$sc_rc" -eq 3 ]] && exit 3
    if [[ "$sc_rc" -eq 0 ]]; then
      luma=$(max_window_luma docs/screens/T447-gamecenter.png)
      diff=$(mean_img_diff "$TMPDIR/desktop.png" docs/screens/T447-gamecenter.png)
      if (( luma > 40 )) && awk -v d="$diff" 'BEGIN{exit !(d+0 > 3.0)}'; then
        sleep 3
        scripts/lodos-screencap.sh docs/screens/T447-gamecenter.png
        gc_ok=1
        break
      fi
    fi
  fi
done
[[ "$gc_ok" -eq 1 ]] || {
  "${ADB[@]}" shell "run-as $PKG cat files/rootfs/tmp/lodos-gc.log 2>/dev/null || true" >&2
  echo "Game Center window did not map/render" >&2
  exit 1
}
GAMECENTER_WINDOW=1

# 6. Start logcat capture, set resolution=1280x720 + launch Hades via the app's CLI/test hook.
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" logcat -v time -s LodOS.GameBridge:I T410-Hades:I Winlator_Renderer:D Winlator_WineClient:D '*:S' > "$TMPDIR/bridge_game.log" &
LOG_PID=$!

run_in_guest "export HADES_EXE='$HADES_EXE'; lodos-gamecenter --set Hades resolution=1280x720 --launch Hades" >/dev/null

# 7. Wait for GameActivity top + Hades.exe process alive.
game_started=0
for _ in $(seq 1 90); do
  TOP=$(top_activity)
  if grep -q 'BlackActivity' <<<"$TOP"; then
    "${ADB[@]}" shell am start -n "$PKG/.GameActivity" >/dev/null 2>&1 || true
    TOP=$(top_activity)
  fi
  if [[ "$TOP" == *"$PKG/.GameActivity"* ]] && "${ADB[@]}" shell "ps -ef | grep -qi '[H]ades\.exe'"; then
    game_started=1
    break
  fi
  "${ADB[@]}" shell pidof "$PKG" >/dev/null || { tail -40 "$TMPDIR/bridge_game.log" >&2; echo 'App exited during game launch' >&2; exit 1; }
  sleep 1
done
[[ "$game_started" -eq 1 ]] || { tail -40 "$TMPDIR/bridge_game.log" >&2; echo "GameActivity/Hades.exe did not start (top=$TOP)" >&2; exit 1; }
GAME_STARTED=1

# 8. Wait up to 120s for non-black rendered frame of Hades.
frame_ok=0
deadline=$(( $(date +%s) + 120 ))
while (( $(date +%s) <= deadline )); do
  TOP=$(top_activity)
  if grep -q 'BlackActivity' <<<"$TOP"; then
    "${ADB[@]}" shell am start -n "$PKG/.GameActivity" >/dev/null 2>&1 || true
    sleep 1
    continue
  fi
  "${ADB[@]}" shell pidof "$PKG" >/dev/null || { tail -40 "$TMPDIR/bridge_game.log" >&2; echo 'App exited before rendering frame' >&2; exit 1; }
  sc_rc=0
  scripts/lodos-screencap.sh docs/screens/T447-game.png || sc_rc=$?
  [[ "$sc_rc" -eq 3 ]] && exit 3
  if [[ "$sc_rc" -eq 0 ]]; then
    luma=$(max_center_luma docs/screens/T447-game.png)
    if (( luma > 40 )) && "${ADB[@]}" shell "ps -ef | grep -qi '[H]ades\.exe'"; then
      frame_ok=1
      break
    fi
  fi
  sleep 2
done
[[ "$frame_ok" -eq 1 ]] || { tail -40 "$TMPDIR/bridge_game.log" >&2; echo 'Game frame remained black within 120s' >&2; exit 1; }
FRAME_NONBLACK=1

kill "$LOG_PID" 2>/dev/null || true
wait "$LOG_PID" 2>/dev/null || true
LOG_PID=

LOG=$(tr -d '\r' < "$TMPDIR/bridge_game.log")
grep -q 'request from lodos-gamecenter' <<<"$LOG" || { tail -30 <<<"$LOG" >&2; echo 'missing bridge log' >&2; exit 1; }
LAUNCH_VIA_BRIDGE=1
grep -q 'APPLY resolution=1280x720' <<<"$LOG" || { tail -30 <<<"$LOG" >&2; echo 'missing applied resolution log' >&2; exit 1; }
SETTING_APPLIED=1

echo "DESKTOP_DIRECT=$DESKTOP_DIRECT"
echo "GAMECENTER_WINDOW=$GAMECENTER_WINDOW"
echo "LAUNCH_VIA_BRIDGE=$LAUNCH_VIA_BRIDGE"
echo "SETTING_APPLIED=$SETTING_APPLIED"
echo "GAME_STARTED=$GAME_STARTED"
echo "FRAME_NONBLACK=$FRAME_NONBLACK"
