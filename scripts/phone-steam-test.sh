#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: launch one Steam game via GameNative/Game Center and verify the first frame appears.
# Usage: bash scripts/phone-steam-test.sh   (env: STEAM_BUILD=1, STEAM_INSTALL_APPID=<id>, STEAM_TEST_APPID=<id>, ANDROID_SERIAL)
# Needs: phone
# T460: Steam (GameNative path) -> Game Center lists installed Steam games -> launch one -> first frame.
# Exit codes: 0 ok, 2 NEEDS_USER (Steam login), 3 NEEDS_USER (install a game). Never prints credentials.
# Env: STEAM_BUILD=1 build+install APK first; STEAM_INSTALL_APPID=<id> install that game (polls every 30s);
#      STEAM_TEST_APPID=<id> launch this installed game instead of the first one.
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh

PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
TMPDIR=$(mktemp -d)
trap 'rm -rf "$TMPDIR"' EXIT
mkdir -p docs/screens

if [[ "${STEAM_BUILD:-0}" == 1 ]]; then
  (cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug </dev/null)
  "${ADB[@]}" install -r "$APK" >/dev/null
fi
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

# 1. Start the app/session; wait for the launch bridge socket.
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start -W -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -n "$PKG/.MainActivity" >/dev/null
ok=0
for _ in $(seq 1 60); do
  if "${ADB[@]}" shell "run-as $PKG test -S files/run/game-launch.sock" >/dev/null 2>&1; then ok=1; break; fi
  sleep 2
done
[[ "$ok" -eq 1 ]] || { echo "launch bridge socket never appeared" >&2; exit 1; }

# 2. Push the current guest Game Center over what the APK installed (so the test works without an APK rebuild).
"${ADB[@]}" shell "run-as $PKG mkdir -p files/rootfs/opt/lodos-gamecenter/lodos_gamecenter"
for f in guest/gamecenter/lodos_gamecenter/*.py; do
  "${ADB[@]}" shell "run-as $PKG sh -c 'cat > files/rootfs/opt/lodos-gamecenter/lodos_gamecenter/$(basename "$f")'" < "$f"
done
for f in lodos-gamecenter lodos-launch-game; do
  "${ADB[@]}" shell "run-as $PKG sh -c 'cat > files/rootfs/usr/local/bin/$f && chmod 755 files/rootfs/usr/local/bin/$f'" < "guest/gamecenter/$f"
done

LG() { run_in_guest "lodos-launch-game $*"; }

# 3. Login state (allow up to 15s for SteamService auto-login on cold app start).
logged=0
for _ in $(seq 1 15); do
  st=$(LG --steam-status 2>&1 || true)
  logged=$(python3 -c 'import json,sys; print(1 if json.loads(sys.argv[1]).get("logged_in") else 0)' "$st" 2>/dev/null || echo 0)
  [[ "$logged" == 1 ]] && break
  sleep 1
done
if [[ "$logged" != 1 ]]; then
  "${ADB[@]}" shell am start -n "$PKG/.steam.SteamLoginActivity" >/dev/null 2>&1 || true
  echo "NEEDS_USER: scan the Steam QR shown on the phone with the Steam mobile app"
  exit 2
fi
echo "STEAM_LOGGED_IN=1"

# 4. Optional install of a chosen game (multi-GB; never automatic).
if [[ -n "${STEAM_INSTALL_APPID:-}" ]]; then
  r=$(LG --steam-install "$STEAM_INSTALL_APPID")
  grep -q '"ok": *true' <<<"$r" || { echo "steam-install rejected: $r" >&2; exit 1; }
  while :; do
    p=$(LG --steam-progress "$STEAM_INSTALL_APPID")
    if grep -q '"ok": *false' <<<"$p"; then echo "steam-progress failed: $p" >&2; exit 1; fi
    echo "STEAM_PROGRESS=$(python3 -c 'import json,sys; print(json.loads(sys.argv[1]).get("progress"))' "$p")"
    grep -q '"done": *true' <<<"$p" && break
    sleep 30
  done
fi

# 5. Installed games and what Game Center lists (same merge function).
inst=$(LG --list-steam)  # id<TAB>name<TAB>exe
if [[ "${STEAM_LIST_ONLY:-0}" == 1 ]]; then echo "$inst"; exit 0; fi
GC_STEAM_LISTED=$(grep -c '^steam:' <<<"$inst" || true)
n=$(LG "--steam-status" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("installed",0))')
STEAM_INSTALLED=$n
echo "STEAM_INSTALLED=$STEAM_INSTALLED"
echo "GC_STEAM_LISTED=$GC_STEAM_LISTED"
if [[ "$STEAM_INSTALLED" -eq 0 ]]; then
  LG --steam-owned | python3 -c 'import json,sys
for g in json.load(sys.stdin): print("  %s\t%s" % (g["appid"], g["name"]))'
  echo "NEEDS_USER: install a game (Kur)"
  exit 3
fi

# 6. Launch one through the bridge with steam_appid; wait for a non-black frame.
if [[ -n "${STEAM_TEST_APPID:-}" ]]; then line=$(grep -P "^steam:${STEAM_TEST_APPID}\t" <<<"$inst" | head -1)
else line=$(head -1 <<<"$inst"); fi
[[ -n "$line" ]] || { echo "no such installed Steam game" >&2; exit 1; }
appid=$(cut -f1 <<<"$line" | cut -d: -f2); gname=$(cut -f2 <<<"$line"); exe=$(cut -f3 <<<"$line")
exename=$(basename "${exe//\\//}")
echo "LAUNCHING appid=$appid name=$gname"

bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
q() { printf "'%s'" "${1//\'/\'\\\'\'}"; }  # shell-quote (names like Don't Starve)
LG --exe "$(q "$exe")" --name "$(q "$gname")" --steam-appid "$appid" ${STEAM_TEST_PROFILE:+--profile "'$STEAM_TEST_PROFILE'"} >/dev/null

frame_ok=0
deadline=$(( $(date +%s) + 180 ))
while (( $(date +%s) <= deadline )); do
  TOP=$(top_activity)
  if grep -q 'BlackActivity' <<<"$TOP"; then "${ADB[@]}" shell am start -n "$PKG/.GameActivity" >/dev/null 2>&1 || true; sleep 1; continue; fi
  "${ADB[@]}" shell pidof "$PKG" >/dev/null || { echo 'app exited during launch' >&2; exit 1; }
  if [[ "$TOP" == *"$PKG/.GameActivity"* ]] && "${ADB[@]}" shell "ps -ef | grep -qiF '[${exename:0:1}]${exename:1}'"; then
    sc_rc=0
    scripts/lodos-screencap.sh "$TMPDIR/frame.png" || sc_rc=$?
    [[ "$sc_rc" -eq 3 ]] && { sleep 3; continue; } # transient: focus null while GameActivity starts
    if [[ "$sc_rc" -eq 0 ]] && (( $(max_center_luma "$TMPDIR/frame.png") > 40 )); then
      cp "$TMPDIR/frame.png" docs/screens/T460-steam.png
      frame_ok=1; break
    fi
  fi
  sleep 3
done
"${ADB[@]}" logcat -d -s LodosSteam | tr -d '\r' | grep 'STEAM_EMU' || true
[[ "$frame_ok" -eq 1 ]] || { echo "no non-black frame within 180s" >&2; exit 1; }
"${ADB[@]}" logcat -d -s LodosSteam | grep -q 'STEAM_EMU' || { echo "no STEAM_EMU log line" >&2; exit 1; }
echo "STEAM_LAUNCH_OK=1"
