#!/usr/bin/env bash
# Purpose: launch-pipeline check for every (or one) installed Steam game: exe/overlay/first-frame/clean-exit lines + SUMMARY.
# Usage: bash scripts/phone-steam-load-test.sh [--all]   (env: STEAM_TEST_APPID=<id>, STEAM_TEST_WAIT, ANDROID_SERIAL)
# Needs: phone
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T469: general Steam launch pipeline check. For every installed Steam game (--all, default) or one game
# (STEAM_TEST_APPID=<id>) it prints one line:
#   GAME appid=<id> name=<name> EXE_OK=<0|1> OVERLAY_OK=<0|1> FIRST_FRAME=<0|1> COLORS_OK=<0|1> CLEAN_EXIT=<0|1> \
#        LOAD_TITLE_S=<s> INGAME_REACHED=<0|1>
# and a final SUMMARY line. Each check is measured on the phone; none is per-game code.
#   EXE_OK      the launched exe is the client (not a server/dedicated exe) and the launch bridge accepted it
#   OVERLAY_OK  before the first game frame the screen is not bare black (loading view with text/spinner) or app log LOADING_OVERLAY_HIDDEN=1 since launch
#   FIRST_FRAME a non-black game frame appears (title or later); LOAD_TITLE_S = seconds to that frame
#   COLORS_OK   scripts/phone-colortest.sh (known pure-red DX11 test through the same GameActivity/DXVK present path) passes;
#               run once per load test, the same present path serves every game (no per-game colour check)
#   CLEAN_EXIT  after the app is force-stopped no LodOS guest/wine process is left running
#   INGAME_REACHED  the centre of the screen keeps animating on its own (informational, not a pipeline check)
# shortcut: OVERLAY_OK is a brightness heuristic on one screenshot (not a view-tree check), upgrade with uiautomator.
# shortcut: a looping menu backdrop counts as INGAME_REACHED; informational only.
set -uo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; cd "$ROOT" || exit 1
source orch/env.sh
# Blasphemous (Unity Mono) only runs with FEX STABILITY (TSO on); this is a per-game preset kept from a1.
steam_profile() {
  local appid=$1
  [[ "$appid" == 774361 ]] && echo '{"emulator":"FEXCore","fexcorePreset":"STABILITY"}' || echo ""
}
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
SAMPLE_WAIT=${STEAM_TEST_WAIT:-140}

# Game area = centre band; the gamepad overlay sits on the edges.
shot() { scripts/lodos-screencap.sh "$T/f.png" || return 1
  python3 - "$T/f.png" "$1" <<'PY'
import sys
from PIL import Image
im=Image.open(sys.argv[1]).convert("L"); w,h=im.size
im.crop((w*3//10,h*2//10,w*7//10,h*7//10)).resize((64,36)).save(sys.argv[2],"PNG")
PY
}
diff() { python3 - "$1" "$2" <<'PY'
import sys
from PIL import Image, ImageChops, ImageStat
print(round(ImageStat.Stat(ImageChops.difference(Image.open(sys.argv[1]),Image.open(sys.argv[2]))).mean[0],2))
PY
}
luma() { python3 -c 'import sys;from PIL import Image,ImageStat;print(int(ImageStat.Stat(Image.open(sys.argv[1])).mean[0]))' "$1"; }
# fraction (per mille) of bright pixels in the whole frame: a loading view has some text/spinner, a black screen has none
bright_permille() { python3 - "$1" <<'PY'
import sys
from PIL import Image
im=Image.open(sys.argv[1]).convert("L").resize((160,90))
px=list(im.getdata()); print(1000*sum(1 for p in px if p>40)//len(px))
PY
}

# Tap LodOS's on-screen A button only while LodOS is in front (screencap refuses otherwise).
press_a() { scripts/lodos-screencap.sh "$T/chk.png" >/dev/null || return 1
  read -r W H < <(python3 -c 'import sys;from PIL import Image;print(*Image.open(sys.argv[1]).size)' "$T/chk.png")
  "${ADB[@]}" shell input tap $((W*876/1000)) $((H*524/1000))
}

# Launch one game and measure the checks; sets the global vars read by emit_line.
run_game() {
  local appid=$1 name=$2 exe=$3 t0 prof
  t0=$(date +%s); prof=$(steam_profile "$appid")
  EXE_OK=0; OVERLAY_OK=0; FIRST_FRAME=0; COLORS_OK=$COLORS_PATH_OK; CLEAN_EXIT=0; LOAD_TITLE_S=-1; INGAME_REACHED=0
  if grep -qiE 'server|dedicated' <<<"$exe"; then EXE_OK=0; else EXE_OK=1; fi

  "${ADB[@]}" shell am force-stop org.lodos.app >/dev/null 2>&1 || true
  sleep 2
  if ! STEAM_TEST_APPID=$appid STEAM_TEST_PROFILE=$prof bash scripts/phone-steam-test.sh >"$T/launch.log" 2>&1; then
    tail -5 "$T/launch.log"; echo "appid=$appid launch failed"; EXE_OK=0; return
  fi

  # Loading phase: first screenshot must not be bare black (OVERLAY_OK), then wait for a non-black game frame.
  local title=0 prev k d dt l changed=0
  for _ in $(seq 1 60); do
    if shot "$T/a.png"; then
      if (( $(luma "$T/a.png") > 8 )); then title=1; break; fi
      (( OVERLAY_OK == 0 )) && (( $(bright_permille "$T/a.png") > 0 )) && OVERLAY_OK=1
    fi
    sleep 3
  done
  if [[ $title == 1 ]]; then FIRST_FRAME=1; LOAD_TITLE_S=$(( $(date +%s) - t0 )); fi
  # Fast launches: first shot is already the game frame; the app's own log proves the overlay covered the gap.
  if (( OVERLAY_OK == 0 )) && "${ADB[@]}" logcat -d -v epoch -s T410-Hades:I 2>/dev/null | awk -v t0="$t0" '$1+0 >= t0 && /LOADING_OVERLAY_HIDDEN=1/ {f=1} END {exit !f}'; then
    OVERLAY_OK=1; echo "OVERLAY_OK via log LOADING_OVERLAY_HIDDEN"
  fi
  echo "LOAD_TITLE_S=$LOAD_TITLE_S"
  if [[ $title == 1 ]]; then
    sleep 5; shot "$T/title.png"; prev="$T/title.png"
    for k in $(seq 1 $(( SAMPLE_WAIT / 9 ))); do
      press_a || { echo "LodOS not in front, abort sampling"; break; }
      sleep 8
      shot "$T/cur.png" || break
      d=$(diff "$prev" "$T/cur.png"); dt=$(diff "$T/title.png" "$T/cur.png"); l=$(luma "$T/cur.png")
      echo "sample $k step_diff=$d title_diff=$dt luma=$l"
      if python3 -c "import sys;sys.exit(0 if float('$d')>2 and float('$dt')>6 and $l>8 else 1)"; then
        changed=$((changed+1))
      else
        changed=0
      fi
      prev="$T/cur.png"
      (( changed >= 4 )) && { INGAME_REACHED=1; echo "LOAD_INGAME_S=$(( $(date +%s) - t0 ))"; break; }
    done
  fi

  # Clean exit: stop the app and make sure nothing LodOS-owned is left running.
  "${ADB[@]}" shell am force-stop org.lodos.app >/dev/null 2>&1 || true
  sleep 3
  if [[ -z "$("${ADB[@]}" shell "ps -A 2>/dev/null | grep -E 'wineserver|\.exe|org\.lodos' | grep -v grep" | tr -d '\r')" ]]; then
    CLEAN_EXIT=1
  fi
}

emit_line() {
  echo "GAME appid=$1 name=$2 EXE_OK=$EXE_OK OVERLAY_OK=$OVERLAY_OK FIRST_FRAME=$FIRST_FRAME COLORS_OK=$COLORS_OK CLEAN_EXIT=$CLEAN_EXIT LOAD_TITLE_S=$LOAD_TITLE_S INGAME_REACHED=$INGAME_REACHED"
}

# Installed games: id<TAB>name<TAB>exe lines from the Game Center list (same as phone-steam-test.sh).
list=$(STEAM_LIST_ONLY=1 bash scripts/phone-steam-test.sh 2>/dev/null | grep -P '^steam:[0-9]+\t' || true)
if [[ -n "${STEAM_TEST_APPID:-}" ]]; then
  list=$(grep -P "^steam:${STEAM_TEST_APPID}\t" <<<"$list" || true)
fi
[[ -n "$list" ]] || { echo "no installed Steam game"; exit 1; }

# Known-colour check of the shared present path (once; see header). Log goes to $T, only the result line is shown.
COLORS_PATH_OK=0
if bash scripts/phone-colortest.sh >"$T/colortest.log" 2>&1; then COLORS_PATH_OK=1; fi
grep '^COLORTEST' "$T/colortest.log" || echo "COLORTEST COLORS_OK=$COLORS_PATH_OK"

total=0; pass=0
while IFS=$'\t' read -r -u 3 idf name exe; do
  appid=${idf#steam:}
  run_game "$appid" "$name" "$exe"
  emit_line "$appid" "$name"
  total=$((total+1))
  if [[ $EXE_OK == 1 && $OVERLAY_OK == 1 && $FIRST_FRAME == 1 && $COLORS_OK == 1 && $CLEAN_EXIT == 1 ]]; then
    pass=$((pass+1))
  fi
done 3<<<"$list"
echo "SUMMARY games=$total all_checks_pass=$pass"
(( pass == total )) || exit 1
