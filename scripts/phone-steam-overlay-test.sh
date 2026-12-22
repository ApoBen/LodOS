#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: test the in-game Steam Shift+Tab overlay (Steam button, friends count, achievements, close).
# Usage: bash scripts/phone-steam-overlay-test.sh   (env: ANDROID_SERIAL; builds/installs debug APK if needed)
# Needs: phone
# T468: In-game Steam Shift+Tab overlay test (Steam button, friends count, achievements, close).
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh

PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
TMPDIR=$(mktemp -d)
REMOTE_DIR=/data/local/tmp/lodos/T468
cleanup() {
  set +e
  "${ADB[@]}" shell "rm -rf $REMOTE_DIR" >/dev/null 2>&1 || true
  rm -rf "$TMPDIR"
  "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

mkdir -p docs/screens "$TMPDIR"
"${ADB[@]}" shell "mkdir -p $REMOTE_DIR" >/dev/null

# 1. Build & install APK.
(cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug </dev/null)
"${ADB[@]}" install -r "$APK" >/dev/null
"${ADB[@]}" shell appops set "$PKG" MANAGE_EXTERNAL_STORAGE allow >/dev/null 2>&1 || true

top_activity() {
  "${ADB[@]}" shell "dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity=|mResumedActivity:' | head -1" | tr -d '\r'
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

find_node_center() {
  python3 - "$1" "$2" "$3" <<'PY'
import re, sys, xml.etree.ElementTree as ET
tree = ET.parse(sys.argv[1])
mode, needle = sys.argv[2], sys.argv[3]
for node in tree.iter("node"):
    val = node.attrib.get("content-desc", "") if mode == "desc" else node.attrib.get("text", "")
    if val == needle or (mode == "prefix" and val.startswith(needle)):
        m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", node.attrib.get("bounds", ""))
        if m:
            x1, y1, x2, y2 = map(int, m.groups())
            print((x1 + x2) // 2, (y1 + y2) // 2)
            sys.exit(0)
sys.exit(1)
PY
}

redact_friends_in_screenshot() {
  python3 - "$1" <<'PY'
import sys
from PIL import Image, ImageFilter
p = sys.argv[1]
im = Image.open(p).convert("RGBA")
w, h = im.size
# Blur the friend rows content region inside the overlay (below tabs, down to card bottom),
# covering avatars and names on the left/center while keeping header, tabs, and action buttons crisp.
box = (int(w * 0.08), int(h * 0.34), int(w * 0.72), int(h * 0.96))
blurred = im.crop(box).filter(ImageFilter.GaussianBlur(radius=30))
im.paste(blurred, box[:2])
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
  "${ADB[@]}" shell "run-as $PKG sh -c \"PROOT_TMP_DIR=$base/cache/proot-tmp PROOT_LOADER=$loader $proot -r $rfs --link2symlink --sysvipc -i 1000:1000 -b /dev -b $shm:/dev/shm -b /proc -b /sys -b $run:/run/lodos -b $display:/run/lodos-host -w /home/lodos /usr/bin/env HOME=/home/lodos USER=lodos LOGNAME=lodos PATH=/usr/local/bin:/usr/bin:/bin XDG_RUNTIME_DIR=/run/lodos /bin/sh -c 'echo $b64 | base64 -d | /bin/sh'\"" | tr -d '\r'
}
LG() { run_in_guest "lodos-launch-game $*"; }

# 2. Boot app & wait for bridge socket.
"${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start -W -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -n "$PKG/.MainActivity" >/dev/null
ok=0
for _ in $(seq 1 60); do
  if "${ADB[@]}" shell "run-as $PKG test -S files/run/game-launch.sock" >/dev/null 2>&1; then ok=1; break; fi
  sleep 2
done
[[ "$ok" -eq 1 ]] || { echo "launch bridge socket never appeared" >&2; exit 1; }

# Sync guest launch helpers so --steam-friends is present in rootfs.
"${ADB[@]}" shell "run-as $PKG mkdir -p files/rootfs/opt/lodos-gamecenter/lodos_gamecenter"
for f in guest/gamecenter/lodos_gamecenter/*.py; do
  "${ADB[@]}" shell "run-as $PKG sh -c 'cat > files/rootfs/opt/lodos-gamecenter/lodos_gamecenter/$(basename "$f")'" < "$f"
done
for f in lodos-gamecenter lodos-launch-game; do
  "${ADB[@]}" shell "run-as $PKG sh -c 'cat > files/rootfs/usr/local/bin/$f && chmod 755 files/rootfs/usr/local/bin/$f'" < "guest/gamecenter/$f"
done

# 3. Wait for Steam login.
logged=0
for _ in $(seq 1 20); do
  st=$(LG --steam-status 2>&1 || true)
  logged=$(python3 -c 'import json,sys; print(1 if json.loads(sys.argv[1]).get("logged_in") else 0)' "$st" 2>/dev/null || echo 0)
  [[ "$logged" -eq 1 ]] && break
  sleep 1
done
if [[ "$logged" -ne 1 ]]; then
  echo "NEEDS_USER: Steam not logged in" >&2
  exit 2
fi

# Wait briefly for FriendsListCallback + PersonaStateCallback to settle after logon.
sleep 3
bridge_friends=$(LG --steam-friends | python3 -c 'import json,sys; print(int(json.load(sys.stdin).get("count", -1)))')
[[ "$bridge_friends" -ge 0 ]] || { echo "invalid bridge friends count: $bridge_friends" >&2; exit 1; }

# 4. Launch an installed Steam game.
inst=$(LG --list-steam)
if [[ -n "${STEAM_TEST_APPID:-}" ]]; then line=$(grep -P "^steam:${STEAM_TEST_APPID}\t" <<<"$inst" | head -1)
else line=$(head -1 <<<"$inst"); fi
[[ -n "$line" ]] || { echo "NEEDS_USER: no installed Steam game" >&2; exit 3; }
appid=$(cut -f1 <<<"$line" | cut -d: -f2); gname=$(cut -f2 <<<"$line"); exe=$(cut -f3 <<<"$line")
exename=$(basename "${exe//\\//}")
echo "LAUNCHING appid=$appid name=$gname"

bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
LG --exe "'$exe'" --name "'$gname'" --steam-appid "$appid" >/dev/null

game_ready=0
deadline=$(( $(date +%s) + 180 ))
while (( $(date +%s) <= deadline )); do
  TOP=$(top_activity)
  if grep -q 'BlackActivity' <<<"$TOP"; then
    "${ADB[@]}" shell am start -n "$PKG/.GameActivity" >/dev/null 2>&1 || true
    sleep 1
    continue
  fi
  "${ADB[@]}" shell pidof "$PKG" >/dev/null || { echo "app exited during launch" >&2; exit 1; }
  if [[ "$TOP" == *"$PKG/.GameActivity"* ]] && "${ADB[@]}" shell "ps -ef | grep -qiF '[${exename:0:1}]${exename:1}'"; then
    sc_rc=0
    scripts/lodos-screencap.sh "$TMPDIR/game.png" 2>/dev/null || sc_rc=$?
    if [[ "$sc_rc" -eq 0 ]] && (( $(max_center_luma "$TMPDIR/game.png") > 30 )); then
      game_ready=1
      break
    fi
  fi
  sleep 3
done
[[ "$game_ready" -eq 1 ]] || { echo "Steam game did not render in GameActivity" >&2; exit 1; }

# 5. Dump UI, find the corner Steam button, and tap it.
dump_ui() {
  "${ADB[@]}" shell "uiautomator dump $REMOTE_DIR/ui.xml >/dev/null"
  "${ADB[@]}" pull "$REMOTE_DIR/ui.xml" "$TMPDIR/ui.xml" >/dev/null
}

dump_ui
read -r sx sy < <(find_node_center "$TMPDIR/ui.xml" desc "Steam")
"${ADB[@]}" shell input tap "$sx" "$sy"

overlay_shown=0
friends_listed=-1
for _ in $(seq 1 15); do
  logs=$("${ADB[@]}" logcat -d -s LodosSteamOverlay | tr -d '\r' || true)
  line_shown=$(grep -E 'OVERLAY_SHOWN=1 FRIENDS_LISTED=[0-9]+' <<<"$logs" | tail -1 || true)
  if [[ -n "$line_shown" ]]; then
    overlay_shown=1
    friends_listed=$(sed -n 's/.*FRIENDS_LISTED=\([0-9][0-9]*\).*/\1/p' <<<"$line_shown")
    break
  fi
  sleep 1
done
[[ "$overlay_shown" -eq 1 ]] || { echo "OVERLAY_SHOWN=1 not logged" >&2; exit 1; }
[[ "$friends_listed" -eq "$bridge_friends" ]] || {
  echo "FRIENDS_LISTED mismatch (overlay=$friends_listed bridge=$bridge_friends)" >&2
  exit 1
}

# Capture screenshot of the overlay (redact real friends if any).
sleep 1
scripts/lodos-screencap.sh docs/screens/T468-overlay.png
if [[ "$friends_listed" -gt 0 ]]; then
  redact_friends_in_screenshot docs/screens/T468-overlay.png
fi

# 6. Switch to Achievements tab and verify ACH_SHOWN=1.
dump_ui
read -r ax ay < <(find_node_center "$TMPDIR/ui.xml" prefix "Başarımlar")
"${ADB[@]}" shell input tap "$ax" "$ay"

ach_shown=0
for _ in $(seq 1 15); do
  logs=$("${ADB[@]}" logcat -d -s LodosSteamOverlay | tr -d '\r' || true)
  if grep -q 'ACH_SHOWN=1' <<<"$logs"; then
    ach_shown=1
    break
  fi
  sleep 1
done
[[ "$ach_shown" -eq 1 ]] || { echo "ACH_SHOWN=1 not logged" >&2; exit 1; }

# 7. Tap Kapat and verify OVERLAY_CLOSED=1 and GameActivity is back on top.
dump_ui
read -r cx cy < <(find_node_center "$TMPDIR/ui.xml" desc "Kapat")
"${ADB[@]}" shell input tap "$cx" "$cy"

overlay_closed=0
for _ in $(seq 1 10); do
  logs=$("${ADB[@]}" logcat -d -s LodosSteamOverlay | tr -d '\r' || true)
  if grep -q 'OVERLAY_CLOSED=1' <<<"$logs"; then
    overlay_closed=1
    break
  fi
  sleep 1
done
[[ "$overlay_closed" -eq 1 ]] || { echo "OVERLAY_CLOSED=1 not logged" >&2; exit 1; }

TOP=$(top_activity)
[[ "$TOP" == *"$PKG/.GameActivity"* ]] || { echo "GameActivity not back on top (top=$TOP)" >&2; exit 1; }

echo "OVERLAY_SHOWN=1"
echo "FRIENDS_LISTED=$friends_listed"
echo "ACH_SHOWN=1"
echo "OVERLAY_CLOSED=1"
