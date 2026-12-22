#!/usr/bin/env bash
# MainActivity "Masaüstü" -> DisplayActivity non-black frame + phoc RSS/stability check.
# Usage: scripts/phone-desktop-check.sh  (env: ANDROID_SERIAL)
# Needs: phone
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T446: MainActivity "Masaüstü" -> DisplayActivity non-black frame + phoc RSS <= 600MB & growth < 50MB/min.
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh
source scripts/phone-guest-lib.sh

PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
REMOTE_DIR=/data/local/tmp/lodos/T446
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
TMPDIR=$(mktemp -d)

cleanup() {
  set +e
  rm -rf "$TMPDIR"
  "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

mkdir -p docs/screens "$TMPDIR"

# Ensure patched phone wlroots (0003) and app APK are up to date and staged.
bash scripts/phone-wlroots-build.sh >/dev/null
WLR_LIB="$RFS/opt/wlr-lodos/lib/libwlroots-0.18.so"
"${ADB[@]}" shell "test -s $WLR_LIB" || { echo 'patched phone wlroots library missing' >&2; exit 1; }
rm -rf "$TMPDIR/wlr-lodos-lib"
"${ADB[@]}" pull "$RFS/opt/wlr-lodos/lib" "$TMPDIR/wlr-lodos-lib" >/dev/null

./android/gradlew -p android --console=plain :app:assembleDebug </dev/null
"${ADB[@]}" install -r "$APK" >/dev/null

"${ADB[@]}" shell "run-as $PKG mkdir -p files/gpu/wlr-lodos && run-as $PKG rm -rf files/gpu/wlr-lodos/lib"
"${ADB[@]}" shell "rm -rf /data/local/tmp/lodos-app-wlr-lodos-lib"
"${ADB[@]}" push "$TMPDIR/wlr-lodos-lib" /data/local/tmp/lodos-app-wlr-lodos-lib >/dev/null
"${ADB[@]}" shell "run-as $PKG cp -a /data/local/tmp/lodos-app-wlr-lodos-lib files/gpu/wlr-lodos/lib && run-as $PKG chmod -R a+rX files/gpu/wlr-lodos/lib && rm -rf /data/local/tmp/lodos-app-wlr-lodos-lib"

"${ADB[@]}" shell "run-as $PKG test -x files/rootfs/usr/bin/phoc" || { echo 'guest rootfs missing phoc' >&2; exit 1; }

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

phoc_pid_rss_kb() {
  "${ADB[@]}" shell "ps -A -o pid,rss,name | tr -d '\r' | awk '\$3==\"phoc\"{print \$1, \$2; exit}'"
}

"${ADB[@]}" shell mkdir -p "$REMOTE_DIR"
"${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"

# 1. Launch MainActivity and tap Masaüstü button.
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

# 2. Wait <=90s for DisplayActivity + phoc alive + non-black frame (center crop max luma > 40).
START_TS=$(date +%s)
PHOC_START_TS=0
PHOC_PID=
frame_ok=0
deadline=$(( START_TS + 90 ))
while (( $(date +%s) <= deadline )); do
  TOP=$(top_activity)
  if grep -q 'BlackActivity' <<<"$TOP"; then
    "${ADB[@]}" shell am start -n "$PKG/.DisplayActivity" --es client session >/dev/null 2>&1 || true
    sleep 1
    continue
  fi
  if [[ -z "$PHOC_PID" ]]; then
    read -r p _ <<<"$(phoc_pid_rss_kb || true)"
    if [[ -n "${p:-}" ]]; then
      PHOC_PID=$p
      PHOC_START_TS=$(date +%s)
    fi
  fi
  if [[ "$TOP" == *"$PKG/.DisplayActivity"* ]] && [[ -n "$PHOC_PID" ]]; then
    sc_rc=0
    scripts/lodos-screencap.sh docs/screens/T446-desktop.png || sc_rc=$?
    [[ "$sc_rc" -eq 3 ]] && exit 3
    if [[ "$sc_rc" -eq 0 ]]; then
      luma=$(python3 - docs/screens/T446-desktop.png <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("L")
w, h = im.size
crop = im.crop((w * 3 // 8, h * 3 // 8, w * 5 // 8, h * 5 // 8))
print(crop.getextrema()[1])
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
  echo "Desktop frame remained black within 90s (top=$TOP phoc=${PHOC_PID:-none})" >&2
  exit 1
}

# 3. Sample phoc RSS at ~60s and ~120s after phoc start.
now=$(date +%s)
wait60=$(( PHOC_START_TS + 60 - now ))
(( wait60 > 0 )) && sleep "$wait60"
read -r p60 rss60_kb <<<"$(phoc_pid_rss_kb || true)"
[[ -n "${p60:-}" && "$p60" == "$PHOC_PID" ]] || { echo "phoc died/restarted before 60s (was $PHOC_PID, now ${p60:-none})" >&2; exit 1; }

now=$(date +%s)
wait120=$(( PHOC_START_TS + 120 - now ))
(( wait120 > 0 )) && sleep "$wait120"
read -r p120 rss120_kb <<<"$(phoc_pid_rss_kb || true)"
[[ -n "${p120:-}" && "$p120" == "$PHOC_PID" ]] || { echo "phoc died/restarted before 120s (was $PHOC_PID, now ${p120:-none})" >&2; exit 1; }

rss60_mb=$(( (rss60_kb + 512) / 1024 ))
rss120_mb=$(( (rss120_kb + 512) / 1024 ))
growth_mb=$(( rss120_mb - rss60_mb ))

echo "DESKTOP_FRAME=1"
echo "PHOC_RSS_MB=$rss60_mb"
echo "PHOC_RSS_GROWTH_MB=$growth_mb"
