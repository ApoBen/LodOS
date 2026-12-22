#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# T438: Krita phone usability test in the app-owned Phosh session.
# Usage: ANDROID_SERIAL=<phone> bash scripts/phone-krita.sh
# Needs: phone, adb, ADB_SERIAL environment, Krita installed in guest rootfs
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh

ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
OUT="$ROOT/build/t438"
PNG="$ROOT/docs/screens/T438-krita.png"
REMOTE_DIR=/data/local/tmp/lodos/t438
mkdir -p "$OUT" docs/screens docs/research

(cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug)
"${ADB[@]}" install -r android/app/build/outputs/apk/debug/app-debug.apk >/dev/null

cleanup() {
  set +e
  if [[ -n "${nlib:-}" ]]; then
    "${ADB[@]}" shell "run-as $PKG $nlib/libtawcroot.so -i 1000:1000 -r /data/user/0/$PKG/files/rootfs -b /dev:/dev -b /proc:/proc -b /sys:/sys -b /data/user/0/$PKG/files/run:/run/lodos -- /usr/bin/env -i HOME=/home/lodos PATH=/usr/bin:/bin /bin/systemctl.lodos stop t438-krita.service" >/dev/null 2>&1 || true
  fi
  "${ADB[@]}" shell "run-as $PKG rm -f files/rootfs/etc/systemd/system/t438-krita.service files/rootfs/tmp/t438-krita.sh" >/dev/null 2>&1 || true
  "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

if ! "${ADB[@]}" shell run-as "$PKG" test -f files/rootfs/etc/debian_version; then
  bash scripts/phone-app-rootfs.sh
fi
if ! "${ADB[@]}" shell run-as "$PKG" test -x files/rootfs/usr/bin/phoc; then
  bash scripts/phone-app-desktop-test.sh
fi

dump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$dump" | head -1)
if [[ -z "$nlib" ]]; then code=$(sed -n 's/.*codePath=//p' <<<"$dump" | head -1); nlib="$code/lib"; fi
nlib="$nlib/arm64"
base="/data/user/0/$PKG"
rootfs="$base/files/rootfs"; shm="$base/files/shm"; run="$base/files/run"
proot="$nlib/libproot.so"; loader="$nlib/libproot_loader.so"

# Install Krita + Xwayland in the private app rootfs via guest apt (only if missing; no pm clear/uninstall).
if ! "${ADB[@]}" shell "run-as $PKG test -x files/rootfs/usr/bin/krita && run-as $PKG test -x files/rootfs/usr/bin/Xwayland"; then
  install_cmd="mkdir -p files/shm; PROOT_TMP_DIR=cache/proot-tmp PROOT_LOADER=$loader $proot -0 -r $rootfs --link2symlink --sysvipc --kill-on-exit -b /dev -b $shm:/dev/shm -b /proc -b /sys -w /root /usr/bin/env -i HOME=/root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin DEBIAN_FRONTEND=noninteractive /bin/sh -c 'apt-get update -q && apt-get install -y -q --no-install-recommends krita xwayland && apt-get clean'"
  install_q=$(printf '%s' "$install_cmd" | sed "s/'/'\\\\''/g")
  "${ADB[@]}" shell "run-as $PKG sh -c '$install_q'" >"$OUT/install.log" 2>&1 || { tail -60 "$OUT/install.log" >&2; exit 1; }
fi

top_activity() {
  "${ADB[@]}" shell "dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity=|mResumedActivity:' | head -1" | tr -d '\r'
}

# Start the regular DisplayActivity -> GuestSessionService flow.
"${ADB[@]}" shell am force-stop "$PKG" || true
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
T0=$(date +%s%3N)
"${ADB[@]}" shell am start -W -n "$PKG/.DisplayActivity" --es client session >/dev/null
ready=0
for _ in $(seq 1 120); do
  TOP=$(top_activity)
  if grep -q 'BlackActivity' <<<"$TOP"; then
    "${ADB[@]}" shell am start -n "$PKG/.DisplayActivity" --es client session >/dev/null 2>&1 || true
    sleep 1
    continue
  fi
  psout=$("${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r')
  if grep -qE '(^|/)phoc([[:space:]]|$)' <<<"$psout" && \
     grep -qE '(^|/)phosh([[:space:]]|$)' <<<"$psout" && \
     "${ADB[@]}" shell "run-as $PKG test -S files/run/wayland-0 && run-as $PKG test -S files/run/session_bus"; then
    if "${ADB[@]}" shell "run-as $PKG ls files/rootfs/tmp/.X11-unix/X0 >/dev/null 2>&1"; then
      ready=1
      break
    fi
  fi
  session_log=$("${ADB[@]}" logcat -d -s LodOS.Session | tr -d '\r')
  if grep -q 'state=Failed' <<<"$session_log"; then
    printf '%s\n' "$session_log" >&2
    exit 1
  fi
  sleep 1
done
[[ "$ready" = 1 ]] || {
  "${ADB[@]}" logcat -d -s LodOS.Session >&2
  echo 'APP_SESSION=NOT_READY' >&2
  exit 1
}

# Wait until DisplayActivity's startup overlay hides and Phosh renders a non-black frame.
for _ in $(seq 1 30); do
  if "${ADB[@]}" logcat -d -s LODOS_DISPLAY | grep -q 'OVERLAY_HIDDEN_MS='; then
    break
  fi
  sleep 0.5
done
sleep 2

# Launch Krita via lodos-init inside the live session container (session client pattern, R59).
cat > "$OUT/t438-krita.sh" <<'GUEST'
#!/bin/sh
set -u
exec >/tmp/t438-krita.log 2>&1
p=
for f in /proc/[0-9]*/cmdline; do
  if tr '\000' ' ' <"$f" 2>/dev/null | grep -q '/usr/libexec/phosh'; then
    p=${f#/proc/}; p=${p%/cmdline}; break
  fi
done
test -n "$p"
eval "$(tr '\000' '\n' </proc/$p/environ | sed 's/^/export /')"
# Avoid Wayland-only /opt/mesa-lodos/lib colliding with X11 GLX in Xwayland clients.
unset LD_LIBRARY_PATH LIBGL_DRIVERS_PATH LIBGL_KOPPER_DRI2 EGL_PLATFORM
# Qt QSaveFile/QFile::copy fail under tawcroot ("Disk full?"), so Krita cannot self-install its default bundles and shows a modal "no resource bundles" dialog that blocks input. Seed them with plain cp (fresh resource dir if bundles are missing).
if [ ! -d "$HOME/.local/share/krita/bundles" ]; then
  rm -rf "$HOME/.local/share/krita"; mkdir -p "$HOME/.local/share/krita/bundles"
  cp /usr/share/krita/bundles/*.bundle "$HOME/.local/share/krita/bundles/"
fi
exec /usr/bin/krita --nosplash --new-image RGBA,U8,900,1200
GUEST
cat > "$OUT/t438-krita.service" <<'UNIT'
[Unit]
Description=T438 Krita session client
[Service]
Type=simple
ExecStart=/tmp/t438-krita.sh
UNIT

"${ADB[@]}" shell mkdir -p "$REMOTE_DIR"
"${ADB[@]}" push "$OUT/t438-krita.sh" "$OUT/t438-krita.service" "$REMOTE_DIR/" >/dev/null
"${ADB[@]}" shell "run-as $PKG sh -c 'rm -f files/rootfs/tmp/t438-krita.log files/rootfs/home/lodos/.local/share/krita.log && cp $REMOTE_DIR/t438-krita.sh files/rootfs/tmp/t438-krita.sh && chmod 755 files/rootfs/tmp/t438-krita.sh && cp $REMOTE_DIR/t438-krita.service files/rootfs/etc/systemd/system/t438-krita.service'"

tawc_guest="$nlib/libtawcroot.so -i 1000:1000 -r $rootfs -b /dev:/dev -b /proc:/proc -b /sys:/sys -b $run:/run/lodos -- /usr/bin/env -i HOME=/home/lodos PATH=/usr/bin:/bin"
"${ADB[@]}" shell "run-as $PKG $tawc_guest /bin/systemctl.lodos daemon-reload"
"${ADB[@]}" shell "run-as $PKG $tawc_guest /bin/systemctl.lodos start t438-krita.service"

# Wait for Krita to open its document and start Xwayland.
mapped=0
for _ in $(seq 1 90); do
  psout=$("${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r')
  if grep -qx 'krita' <<<"$psout" && grep -qx 'Xwayland' <<<"$psout" && \
     "${ADB[@]}" shell "run-as $PKG grep -q 'Created image' files/rootfs/home/lodos/.local/share/krita.log 2>/dev/null"; then
    mapped=1
    T1=$(date +%s%3N)
    break
  fi
  sleep 1
done
if [[ "$mapped" != 1 ]]; then
  echo 'KRITA_STDERR_LAST_30:' >&2
  "${ADB[@]}" shell "run-as $PKG tail -30 files/rootfs/tmp/t438-krita.log 2>/dev/null" >&2 || true
  echo 'KRITA_WINDOW_TIMEOUT=1' >&2
  exit 1
fi
LAUNCH_MS=$((T1 - T0))

sleep 3
WM_SIZE=$("${ADB[@]}" shell wm size | tr -d '\r' | grep -oP '[0-9]+x[0-9]+' | tail -1)
WM_W=${WM_SIZE%x*}
WM_H=${WM_SIZE#*x}

# Dismiss any startup warning dialog and bring Krita out of Phosh overview if needed.
"${ADB[@]}" shell input keyevent 66
sleep 1
"${ADB[@]}" shell input tap "$((WM_W / 2))" "$((WM_H * 22 / 100))"
sleep 2

scripts/lodos-screencap.sh "$OUT/canvas-before.png"
"${ADB[@]}" shell input swipe "$((WM_W * 35 / 100))" "$((WM_H * 45 / 100))" "$((WM_W * 50 / 100))" "$((WM_H * 55 / 100))" 900
sleep 2
scripts/lodos-screencap.sh "$PNG"

TOP=$(top_activity)
grep -q 'DisplayActivity' <<<"$TOP" || { echo "DISPLAY_NOT_TOP=$TOP" >&2; exit 1; }
python3 - "$OUT/canvas-before.png" "$PNG" <<'PY'
from PIL import Image, ImageChops
import sys
a = Image.open(sys.argv[1]).convert('RGB')
b = Image.open(sys.argv[2]).convert('RGB')
assert a.size == b.size
changed = ImageChops.difference(a, b).getbbox() is not None
print('STROKE_DRAWN=' + ('1' if changed else '0'))
PY

ver=$("${ADB[@]}" shell "run-as $PKG $tawc_guest /usr/bin/dpkg-query -W -f='\${Version}' krita" 2>/dev/null | tr -d '\r' || true)
ver=${ver#*:}
[[ -n "$ver" ]] || ver=unknown
echo "KRITA_VER=$ver"
echo "LAUNCH_MS=$LAUNCH_MS"
# shortcut: UI_SCALE_OK is a manual read of docs/screens/T438-krita.png (menu text ~27px < 61px = 3mm at 520dpi); automate text-height measurement later
echo "UI_SCALE_MIN_PX=$(( 3 * 520 / 25 ))"
echo "UI_SCALE_OK=0"
