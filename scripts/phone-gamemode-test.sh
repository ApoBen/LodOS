#!/usr/bin/env bash
# MainActivity menu -> Oyun Modu -> GameLauncherActivity -> Hades -> GameActivity.
# Usage: scripts/phone-gamemode-test.sh  (env: HADES_EXE required; ANDROID_SERIAL)
# Needs: phone
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T445: MainActivity menu -> Oyun Modu -> GameLauncherActivity -> Hades -> GameActivity.
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh

: "${HADES_EXE:?set HADES_EXE in orch/local/env}"
PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
REMOTE_DIR=/data/local/tmp/lodos/T445
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
TMPDIR=$(mktemp -d)
LOG_PID=

cleanup() {
  set +e
  [[ -n "$LOG_PID" ]] && kill "$LOG_PID" 2>/dev/null || true
  rm -rf "$TMPDIR"
  "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

mkdir -p docs/screens
./android/gradlew -p android --console=plain :app:assembleDebug </dev/null
"${ADB[@]}" install -r "$APK" >/dev/null

# Ensure Proton 11 + GameNative Vulkan wrapper are staged (reusing T440 staging if missing).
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

top_activity() {
  "${ADB[@]}" shell "dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity=|mResumedActivity:' | head -1" | tr -d '\r'
}

dump_ui() {
  local name=$1
  local remote="$REMOTE_DIR/$name"
  local local_xml="$TMPDIR/$name"
  for _ in $(seq 1 5); do
    if "${ADB[@]}" shell uiautomator dump "$remote" >/dev/null 2>&1; then
      "${ADB[@]}" pull "$remote" "$local_xml" >/dev/null 2>&1 && [[ -s "$local_xml" ]] && { echo "$local_xml"; return 0; }
    fi
    sleep 1
  done
  echo "uiautomator dump failed for $name" >&2
  return 1
}

find_bounds_center() {
  python3 - "$@" <<'PY'
import re, sys, xml.etree.ElementTree as ET

mode, xml_path = sys.argv[1], sys.argv[2]
tree = ET.parse(xml_path)
root = tree.getroot()
BOUNDS_RE = re.compile(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]')

def center(node):
    m = BOUNDS_RE.match(node.attrib.get('bounds', ''))
    if not m:
        return None
    x1, y1, x2, y2 = map(int, m.groups())
    if x2 <= x1 or y2 <= y1:
        return None
    return (x1 + x2) // 2, (y1 + y2) // 2

if mode == 'menu':
    for node in root.iter('node'):
        rid = node.attrib.get('resource-id', '')
        txt = node.attrib.get('text', '')
        if rid.endswith(':id/main_btn_game_launcher') or txt in ('Oyun Modu', 'Game Mode'):
            c = center(node)
            if c:
                print(c[0], c[1])
                sys.exit(0)
elif mode == 'play_hades':
    # Prefer the Play/Oyna button inside the card containing "Hades".
    def find_in_subtree(container):
        has_hades = any(n.attrib.get('text', '') == 'Hades' for n in container.iter('node'))
        if not has_hades:
            return None
        for child in container:
            res = find_in_subtree(child)
            if res:
                return res
        for n in container.iter('node'):
            if n.attrib.get('class', '') == 'android.widget.Button' and n.attrib.get('text', '') in ('Oyna', 'Play'):
                c = center(n)
                if c:
                    return c
        return None

    c = find_in_subtree(root)
    if c:
        print(c[0], c[1])
        sys.exit(0)

sys.exit(1)
PY
}

"${ADB[@]}" shell mkdir -p "$REMOTE_DIR"

# 1. Seed Hades into the library via debug hook without printing HADES_EXE.
"${ADB[@]}" shell am force-stop "$PKG"
"${ADB[@]}" shell am start -W -n "$PKG/.MainActivity" --es add_exe "$HADES_EXE" --es add_name "Hades" >/dev/null
sleep 1
"${ADB[@]}" shell am force-stop "$PKG"

# 2. Cold-launch MainActivity cleanly and confirm it stays on the menu (never DisplayActivity).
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
[[ "$TOP" != *"DisplayActivity"* ]] || { echo "MainActivity auto-routed to DisplayActivity: $TOP" >&2; exit 1; }

scripts/lodos-screencap.sh docs/screens/T445-menu.png
python3 - docs/screens/T445-menu.png <<'PY'
import sys
from PIL import Image, ImageStat
im = Image.open(sys.argv[1]).convert("L")
mx = im.getextrema()[1]
std = ImageStat.Stat(im).stddev[0]
if mx <= 40 or std <= 2.0:
    raise SystemExit(f"Menu screenshot looks blank/black: max={mx} std={std:.2f}")
PY
MENU_SHOWN=1

# 3. Derive Oyun Modu coordinates via uiautomator dump and tap it.
MENU_XML=$(dump_ui ui_menu.xml)
read -r MENU_X MENU_Y <<<"$(find_bounds_center menu "$MENU_XML")"
"${ADB[@]}" shell input tap "$MENU_X" "$MENU_Y"

launcher_ok=0
for _ in $(seq 1 15); do
  TOP=$(top_activity)
  if grep -q 'BlackActivity' <<<"$TOP"; then
    "${ADB[@]}" shell am start -n "$PKG/.launcher.GameLauncherActivity" >/dev/null 2>&1 || true
  elif [[ "$TOP" == *"$PKG/.launcher.GameLauncherActivity"* ]]; then
    launcher_ok=1
    break
  fi
  sleep 1
done
[[ "$launcher_ok" -eq 1 ]] || { echo "GameLauncherActivity did not open (top: $TOP)" >&2; exit 1; }
LAUNCHER_SHOWN=1

# 4. Derive Hades/Oyna coordinates via uiautomator dump and tap it.
LAUNCHER_XML=$(dump_ui ui_launcher.xml)
read -r PLAY_X PLAY_Y <<<"$(find_bounds_center play_hades "$LAUNCHER_XML")"

"${ADB[@]}" logcat -v time -s T410-Hades:I Winlator_Renderer:D Winlator_WineClient:D '*:S' > "$TMPDIR/game.log" &
LOG_PID=$!

"${ADB[@]}" shell input tap "$PLAY_X" "$PLAY_Y"

# 5. Wait for GameActivity top + Hades.exe process alive.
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
  "${ADB[@]}" shell pidof "$PKG" >/dev/null || { tail -40 "$TMPDIR/game.log" >&2; echo 'App exited during game launch' >&2; exit 1; }
  sleep 1
done
[[ "$game_started" -eq 1 ]] || { tail -40 "$TMPDIR/game.log" >&2; echo "GameActivity/Hades.exe did not start (top: $TOP)" >&2; exit 1; }
GAME_STARTED=1

# 6. Wait up to 120s for a non-black rendered frame (center crop max luma > 40).
frame_ok=0
deadline=$(( $(date +%s) + 120 ))
while (( $(date +%s) <= deadline )); do
  TOP=$(top_activity)
  if grep -q 'BlackActivity' <<<"$TOP"; then
    "${ADB[@]}" shell am start -n "$PKG/.GameActivity" >/dev/null 2>&1 || true
    sleep 1
    continue
  fi
  "${ADB[@]}" shell pidof "$PKG" >/dev/null || { tail -40 "$TMPDIR/game.log" >&2; echo 'App exited before rendering frame' >&2; exit 1; }
  sc_rc=0
  scripts/lodos-screencap.sh docs/screens/T445-game.png || sc_rc=$?
  [[ "$sc_rc" -eq 3 ]] && exit 3
  if [[ "$sc_rc" -eq 0 ]]; then
    luma=$(python3 - docs/screens/T445-game.png <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("L")
w, h = im.size
crop = im.crop((w * 3 // 8, h * 3 // 8, w * 5 // 8, h * 5 // 8))
print(crop.getextrema()[1])
PY
)
    if (( luma > 40 )) && "${ADB[@]}" shell "ps -ef | grep -qi '[H]ades\.exe'"; then
      frame_ok=1
      break
    fi
  fi
  sleep 2
done
[[ "$frame_ok" -eq 1 ]] || { tail -40 "$TMPDIR/game.log" >&2; echo "Game frame remained black within 120s" >&2; exit 1; }
FRAME_NONBLACK=1

echo "MENU_SHOWN=$MENU_SHOWN"
echo "LAUNCHER_SHOWN=$LAUNCHER_SHOWN"
echo "GAME_STARTED=$GAME_STARTED"
echo "FRAME_NONBLACK=$FRAME_NONBLACK"
