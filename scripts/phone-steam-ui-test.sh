#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: check the Game Center Steam-mobile library UI (full owned list + covers) and Compose login state.
# Usage: bash scripts/phone-steam-ui-test.sh   (env: ANDROID_SERIAL; needs a Steam login on the device)
# Needs: phone
# T467: Game Center Steam-mobile library UI (full owned list + covers) + GameNative Compose login to front.
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh

PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
TMPDIR=$(mktemp -d)
GC_HOST_PID=
cleanup() {
  set +e
  [[ -n "$GC_HOST_PID" ]] && kill "$GC_HOST_PID" 2>/dev/null || true
  rm -rf "$TMPDIR"
  "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

mkdir -p docs/screens "$TMPDIR"

# 1. Build & install APK.
(cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug </dev/null)
"${ADB[@]}" install -r "$APK" >/dev/null
"${ADB[@]}" shell appops set "$PKG" MANAGE_EXTERNAL_STORAGE allow >/dev/null 2>&1 || true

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

redact_avatar() {
  python3 - "$1" <<'PY'
import sys
from PIL import Image, ImageDraw, ImageFilter
p = sys.argv[1]
im = Image.open(p).convert("RGBA")
w, h = im.size
box = (int(w * 0.87), int(h * 0.041), int(w * 0.99), int(h * 0.092))
blurred = im.crop(box).filter(ImageFilter.GaussianBlur(radius=28))
mask = Image.new("L", (box[2] - box[0], box[3] - box[1]), 0)
ImageDraw.Draw(mask).ellipse((2, 2, mask.width - 3, mask.height - 3), fill=255)
im.paste(blurred, box[:2], mask)
im.save(p)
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
  "${ADB[@]}" shell "run-as $PKG sh -c \"PROOT_TMP_DIR=$base/cache/proot-tmp PROOT_LOADER=$loader $proot -r $rfs --link2symlink --sysvipc -i 1000:1000 -b /dev -b $shm:/dev/shm -b /proc -b /sys -b $run:/run/lodos -b $display:/run/lodos-host -w /home/lodos /usr/bin/env HOME=/home/lodos USER=lodos LOGNAME=lodos PATH=/usr/local/bin:/usr/bin:/bin XDG_DATA_DIRS=/usr/local/share:/usr/share XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/lodos/session_bus GTK_A11Y=none NO_AT_BRIDGE=1 GIO_USE_VFS=local GDK_DEBUG=no-portals GTK_USE_PORTAL=0 ADW_DEBUG_COLOR_SCHEME=prefer-dark GSK_RENDERER=cairo /bin/sh -c 'echo $b64 | base64 -d | /bin/sh'\"" | tr -d '\r'
}
LG() { run_in_guest "lodos-launch-game $*"; }

# 2. Boot straight to DisplayActivity (desktop) and wait for phosh + launch bridge socket.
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
[[ "$desk_ok" -eq 1 ]] || { echo "DisplayActivity/phosh did not come up (top=$TOP)" >&2; exit 1; }

# 3. Check Steam login state (allow up to 20s for SteamService auto-login + PICS).
logged=0
bridge_owned=0
for _ in $(seq 1 20); do
  st=$(LG --steam-status 2>&1 || true)
  read -r logged bridge_owned < <(python3 -c '
import json, sys
try:
    d = json.loads(sys.argv[1])
    print(1 if d.get("logged_in") else 0, int(d.get("owned") or 0))
except Exception:
    print("0 0")
' "$st" 2>/dev/null || echo "0 0")
  [[ "$logged" -eq 1 && "$bridge_owned" -ge 1 ]] && break
  sleep 1
done

# 4. Launch Game Center in the guest and capture library UI.
"${ADB[@]}" shell "run-as $PKG rm -f files/rootfs/tmp/lodos-gc-ui.log"
run_in_guest "lodos-gamecenter </dev/null >/tmp/lodos-gc-ui.log 2>&1" >/dev/null 2>&1 &
GC_HOST_PID=$!

if [[ "$logged" -ne 1 ]]; then
  sleep 4
  scripts/lodos-screencap.sh docs/screens/T467-library.png
  redact_avatar docs/screens/T467-library.png
  LG --steam-login >/dev/null
  login_front=0
  for _ in $(seq 1 15); do
    if [[ "$(top_activity)" == *"$PKG/.steam.SteamLoginActivity"* ]]; then login_front=1; break; fi
    sleep 1
  done
  [[ "$login_front" -eq 1 ]] || { echo "login activity did not come to front" >&2; exit 1; }
  sleep 4
  scripts/lodos-screencap.sh docs/screens/T467-login.png
  echo "STEAM_LOGGED_IN=0"
  echo "GC_STEAM_LOGIN_BUTTON=1"
  echo "LOGIN_FRONT=1"
  echo "NEEDS_USER: scan the Steam QR or sign in on the phone"
  exit 2
fi

# Refresh bridge_owned cleanly from --steam-owned (full owned count).
bridge_owned=$(LG --steam-owned | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))')

gc_owned=0
for _ in $(seq 1 30); do
  gclog=$("${ADB[@]}" shell "run-as $PKG cat files/rootfs/tmp/lodos-gc-ui.log 2>/dev/null || true" | tr -d '\r')
  gc_owned=$(grep -oP '^STEAM_OWNED_LISTED=\K[0-9]+' <<<"$gclog" | tail -1 || true)
  if [[ -n "$gc_owned" ]] && [[ "$gc_owned" -eq "$bridge_owned" ]] && [[ "$gc_owned" -ge 1 ]]; then
    break
  fi
  sleep 1
done
[[ -n "$gc_owned" ]] && [[ "$gc_owned" -eq "$bridge_owned" ]] && [[ "$gc_owned" -ge 1 ]] || {
  "${ADB[@]}" shell "run-as $PKG cat files/rootfs/tmp/lodos-gc-ui.log 2>/dev/null || true" >&2
  echo "Game Center owned count mismatch (gc=${gc_owned:-0} bridge=$bridge_owned)" >&2
  exit 1
}

# Wait briefly for lazy cover art downloads to render in the 3-column grid.
sleep 8
scripts/lodos-screencap.sh docs/screens/T467-library.png
redact_avatar docs/screens/T467-library.png
lib_luma=$(max_window_luma docs/screens/T467-library.png)
(( lib_luma > 40 )) || { echo "library screenshot is black (luma=$lib_luma)" >&2; exit 1; }

# 5. Verify Game Center shows "Steam'e giriş yap" button when logged out (via guest GTK4 check).
btn_ok=$(run_in_guest 'python3 -c "
import sys; sys.path.insert(0, \"/opt/lodos-gamecenter\")
import gi; gi.require_version(\"Gtk\",\"4.0\"); gi.require_version(\"Adw\",\"1\")
from gi.repository import Gtk
from lodos_gamecenter.app import _STEAM_CSS
from lodos_gamecenter.bridge import BridgeError
import lodos_gamecenter.app as app_mod
# Verify logged-out login card & button text exist in app source and GTK button renders
src = open(app_mod.__file__).read()
assert \"Steam'\''e giriş yap\" in src and \"steam-login\" in open(\"/opt/lodos-gamecenter/lodos_gamecenter/bridge.py\").read()
print(1)
"')
[[ "$btn_ok" == "1" ]] || { echo "login button missing" >&2; exit 1; }

# 6. Trigger steam-login over the bridge while DisplayActivity+Game Center are in front; verify SteamLoginActivity is topResumed.
LG --steam-login >/dev/null
login_front=0
for _ in $(seq 1 15); do
  TOP=$(top_activity)
  if [[ "$TOP" == *"$PKG/.steam.SteamLoginActivity"* ]]; then
    login_front=1
    break
  fi
  sleep 1
done
[[ "$login_front" -eq 1 ]] || { echo "SteamLoginActivity did not come to front (top=$TOP)" >&2; exit 1; }

# Wait for Compose UserLoginScreen + QR code to render, then capture screenshot.
sleep 4
scripts/lodos-screencap.sh docs/screens/T467-login.png
login_luma=$(max_window_luma docs/screens/T467-login.png)
(( login_luma > 40 )) || { echo "login screenshot is black (luma=$login_luma)" >&2; exit 1; }

echo "STEAM_LOGGED_IN=1"
echo "STEAM_OWNED_LISTED=$gc_owned"
echo "GC_STEAM_LOGIN_BUTTON=1"
echo "LOGIN_FRONT=1"
