#!/usr/bin/env bash
# phosh desktop scale (520dpi), 1:1 mode==surface and touch accuracy verification.
# Usage: scripts/phone-desktop-scale-test.sh  (env: ANDROID_SERIAL)
# Needs: phone
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T448: Verify phosh desktop scale (520dpi), 1:1 mode==surface without top black band, and touch accuracy.
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh
source scripts/phone-guest-lib.sh

PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
REMOTE_DIR=/data/local/tmp/lodos/T448
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
TMPDIR=$(mktemp -d)

cleanup() {
  set +e
  rm -rf "$TMPDIR"
  "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

mkdir -p docs/screens "$TMPDIR"

# 1. Keep liblodos_wl.so and APK up to date, and ensure wlr-lodos is staged if available.
JNI_WL=android/app/src/main/jniLibs/arm64-v8a/liblodos_wl.so
if [[ ! -f "$JNI_WL" ]] || [[ -n "$(find native/lodos-wl/src native/lodos-wl/Cargo.toml -newer "$JNI_WL" 2>/dev/null)" ]]; then
  bash scripts/build-rs.sh native/lodos-wl
  install -m 755 build/rs/arm64/liblodos_wl.so "$JNI_WL"
fi

if ! "${ADB[@]}" shell "run-as $PKG test -s files/gpu/wlr-lodos/lib/libwlroots-0.18.so" >/dev/null 2>&1; then
  bash scripts/phone-wlroots-build.sh >/dev/null
  "${ADB[@]}" pull "$RFS/opt/wlr-lodos/lib" "$TMPDIR/wlr-lodos-lib" >/dev/null
  "${ADB[@]}" shell "run-as $PKG mkdir -p files/gpu/wlr-lodos && run-as $PKG rm -rf files/gpu/wlr-lodos/lib"
  "${ADB[@]}" shell "rm -rf /data/local/tmp/lodos-app-wlr-lodos-lib"
  "${ADB[@]}" push "$TMPDIR/wlr-lodos-lib" /data/local/tmp/lodos-app-wlr-lodos-lib >/dev/null
  "${ADB[@]}" shell "run-as $PKG cp -a /data/local/tmp/lodos-app-wlr-lodos-lib files/gpu/wlr-lodos/lib && run-as $PKG chmod -R a+rX files/gpu/wlr-lodos/lib && rm -rf /data/local/tmp/lodos-app-wlr-lodos-lib"
fi

(cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug)
"${ADB[@]}" install -r "$APK" >/dev/null

"${ADB[@]}" shell "run-as $PKG test -x files/rootfs/usr/bin/phoc" || { echo 'guest rootfs missing phoc' >&2; exit 1; }

top_activity() {
  "${ADB[@]}" shell "dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity=|mResumedActivity:' | head -1" | tr -d '\r'
}

dump_ui() {
  local name=$1 remote="$REMOTE_DIR/$1" local_xml="$TMPDIR/$1"
  for _ in $(seq 1 5); do
    if "${ADB[@]}" shell uiautomator dump "$remote" >/dev/null 2>&1; then
      "${ADB[@]}" pull "$remote" "$local_xml" >/dev/null 2>&1 && [[ -s "$local_xml" ]] && { echo "$local_xml"; return 0; }
    fi
    sleep 1
  done
  echo "uiautomator dump failed for $name" >&2
  return 1
}

find_desktop_btn() {
  python3 - "$1" <<'PY'
import re, sys, xml.etree.ElementTree as ET
tree = ET.parse(sys.argv[1])
BOUNDS_RE = re.compile(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]')
for node in tree.getroot().iter('node'):
    rid = node.attrib.get('resource-id', '')
    txt = node.attrib.get('text', '')
    if rid.endswith(':id/main_btn_desktop') or 'MASAÜSTÜ' in txt.upper() or 'DESKTOP' in txt.upper():
        m = BOUNDS_RE.match(node.attrib.get('bounds', ''))
        if m:
            x1, y1, x2, y2 = map(int, m.groups())
            if x2 > x1 and y2 > y1:
                print((x1 + x2) // 2, (y1 + y2) // 2)
                sys.exit(0)
sys.exit(1)
PY
}

# 2. Launch MainActivity -> tap Masaüstü -> wait for DisplayActivity + phosh + non-black frame.
"${ADB[@]}" shell mkdir -p "$REMOTE_DIR"
"${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start -W -n "$PKG/.MainActivity" >/dev/null
sleep 2
TOP=$(top_activity)
if grep -q 'BlackActivity' <<<"$TOP"; then
  "${ADB[@]}" shell am start -W -n "$PKG/.MainActivity" >/dev/null
  sleep 2
  TOP=$(top_activity)
fi
[[ "$TOP" == *"$PKG/.MainActivity"* ]] || { echo "Expected MainActivity on top, got: $TOP" >&2; exit 1; }

MENU_XML=$(dump_ui ui_menu.xml)
read -r DESK_X DESK_Y <<<"$(find_desktop_btn "$MENU_XML")"
"${ADB[@]}" shell input tap "$DESK_X" "$DESK_Y"

frame_ok=0
deadline=$(( $(date +%s) + 90 ))
while (( $(date +%s) <= deadline )); do
  TOP=$(top_activity)
  if grep -q 'BlackActivity' <<<"$TOP"; then
    "${ADB[@]}" shell am start -n "$PKG/.DisplayActivity" --es client session >/dev/null 2>&1 || true
    sleep 1
    continue
  fi
  if [[ "$TOP" == *"$PKG/.DisplayActivity"* ]] && \
     "${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r' | grep -qE '(^|/)phosh([[:space:]]|$)'; then
    sc_rc=0
    scripts/lodos-screencap.sh docs/screens/T448-desktop.png || sc_rc=$?
    [[ "$sc_rc" -eq 3 ]] && exit 3
    if [[ "$sc_rc" -eq 0 ]]; then
      luma=$(python3 - docs/screens/T448-desktop.png <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("L")
w, h = im.size
print(im.crop((w * 3 // 8, h * 3 // 8, w * 5 // 8, h * 5 // 8)).getextrema()[1])
PY
)
      if (( luma > 40 )); then
        frame_ok=1
        break
      fi
    fi
  fi
  sleep 2
done
[[ "$frame_ok" -eq 1 ]] || {
  "${ADB[@]}" shell "run-as $PKG tail -40 files/rootfs/tmp/lodos-desk/init.log" >&2 || true
  echo "Desktop frame remained black within 90s (top=$TOP)" >&2
  exit 1
}

# Settle slightly for phosh shell icons/panel before final screenshot.
sleep 2
scripts/lodos-screencap.sh docs/screens/T448-desktop.png

# 3. Inspect SurfaceView pixel size, top black band, and guest phoc wlr-randr mode & scale.
SURFACE=$("${ADB[@]}" shell "run-as $PKG cat files/display/surface_size" | tr -d '\r\n')
TOP_BAND_PX=$(python3 - docs/screens/T448-desktop.png <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
px = im.load()
band = 0
for y in range(im.height):
    if any(max(px[x, y]) > 8 for x in range(0, im.width, 4)):
        break
    band += 1
print(band)
PY
)

dump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$dump" | head -1)
if [[ -z "$nlib" ]]; then code=$(sed -n 's/.*codePath=//p' <<<"$dump" | head -1); nlib="$code/lib"; fi
nlib="$nlib/arm64"
base=/data/user/0/$PKG
rfs=$base/files/rootfs; shm=$base/files/shm; run=$base/files/run; display=$base/files/display
proot="$nlib/libproot.so"; loader="$nlib/libproot_loader.so"
guest_env="PROOT_TMP_DIR=$base/cache/proot-tmp PROOT_LOADER=$loader $proot -r $rfs --link2symlink --sysvipc --kill-on-exit -i 1000:1000 -b /dev -b $shm:/dev/shm -b /proc -b /sys -b $run:/run/lodos -b $display:/run/lodos-host -w /home/lodos /usr/bin/env HOME=/home/lodos PATH=/usr/local/bin:/usr/bin:/bin XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=wayland-0"

if ! "${ADB[@]}" shell "run-as $PKG test -x files/rootfs/usr/bin/wlr-randr" >/dev/null 2>&1; then
  guest_root="PROOT_TMP_DIR=$base/cache/proot-tmp PROOT_LOADER=$loader $proot -0 -r $rfs --link2symlink --sysvipc --kill-on-exit -b /dev -b $shm:/dev/shm -b /proc -b /sys -w /root /usr/bin/env HOME=/root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin DEBIAN_FRONTEND=noninteractive"
  "${ADB[@]}" shell run-as "$PKG" sh -c "\"$guest_root apt-get update -q && $guest_root apt-get install -y -q --no-install-recommends wlr-randr\"" >/dev/null
fi

WLR_OUT=$("${ADB[@]}" shell run-as "$PKG" sh -c "\"$guest_env wlr-randr\"" | tr -d '\r')
read -r MODE OUTPUT_SCALE <<<"$(python3 - "$WLR_OUT" <<'PY'
import re, sys
txt = sys.argv[1]
mode_m = re.search(r'(\d+x\d+)\s+px[^\n]*\(current\)', txt)
scale_m = re.search(r'Scale:\s*([0-9.]+)', txt)
mode = mode_m.group(1) if mode_m else ""
scale = scale_m.group(1).rstrip('0').rstrip('.') if scale_m else ""
print(mode, scale)
PY
)"

# 4. Touch accuracy test: inject 5 input taps (4 corners + center) from wm size and read lodos-wl touch down coords.
WM_SIZE=$("${ADB[@]}" shell wm size | tr -d '\r' | grep -oP '[0-9]+x[0-9]+' | tail -1)
WM_W=${WM_SIZE%x*}
WM_H=${WM_SIZE#*x}
M=40
POINTS=("$M,$M" "$((WM_W - M)),$M" "$((WM_W / 2)),$((WM_H / 2))" "$M,$((WM_H - M))" "$((WM_W - M)),$((WM_H - M))")

MAX_ERR=0
for pt in "${POINTS[@]}"; do
  tx=${pt%,*}
  ty=${pt#*,}
  bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
  "${ADB[@]}" shell input tap "$tx" "$ty"
  got=""
  for _ in $(seq 1 20); do
    got=$("${ADB[@]}" logcat -d -s LODOS_WL | tr -d '\r' | grep -oP 'touch down slot=[0-9]+ x=\K[0-9.-]+ y=[0-9.-]+' | tail -1 || true)
    [[ -n "$got" ]] && break
    sleep 0.1
  done
  [[ -n "$got" ]] || { echo "No touch down logged for tap ($tx,$ty)" >&2; exit 1; }
  rx=${got%% *}
  ry=${got#* y=}
  err=$(python3 - "$tx" "$ty" "$rx" "$ry" <<'PY'
import sys
tx, ty, rx, ry = map(float, sys.argv[1:5])
print(int(round(max(abs(rx - tx), abs(ry - ty)))))
PY
)
  (( err > MAX_ERR )) && MAX_ERR=$err
done

echo "OUTPUT_SCALE=$OUTPUT_SCALE"
echo "MODE=$MODE"
echo "SURFACE=$SURFACE"
echo "TOP_BAND_PX=$TOP_BAND_PX"
echo "TOUCH_MAX_ERR_PX=$MAX_ERR"
