#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T469: launch installed Steam games (STEAM_TEST_APPID=<id> for one, else all installed ones, fastest first) and
# measure how long the game takes to get past the title screen into a running scene.
# After the title appears the test presses LodOS's own on-screen A button (adb keyevents do not reach the guest
# gamepad) once per sample, which walks any "press any button" / main-menu / dialog default focus.
# In-game signal (general, no game names or log parsing): the game area keeps changing on its own for 4
# consecutive samples (consecutive frames differ > 2) while being non-black and different from the title frame.
# A static screen (loading, modal, hang) or the title itself never counts: a game stuck after the title fails.
# Prints LOAD_TITLE_S, INGAME_REACHED=0/1, LOAD_INGAME_S. Exit 0 only if some game reaches the game.
# shortcut: a looping background (menu with animated backdrop) counts as in-game; upgrade to per-game log markers if needed.
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; cd "$ROOT"
source orch/env.sh
# Blasphemous (Unity Mono) only runs with FEX STABILITY (TSO on); GameNative default is INTERMEDIATE too, so this is a per-game preset.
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

# Tap LodOS's on-screen A button only while LodOS is in front (screencap refuses otherwise).
press_a() { scripts/lodos-screencap.sh "$T/chk.png" >/dev/null || return 1
  read -r W H < <(python3 -c 'import sys;from PIL import Image;print(*Image.open(sys.argv[1]).size)' "$T/chk.png")
  "${ADB[@]}" shell input tap $((W*876/1000)) $((H*524/1000))
}

# One game: launch, wait for title, nudge the menu, watch for a scene that animates by itself.
try_game() {
  local title=0
  grep -E 'LAUNCHING|STEAM_' "$T/launch.log" | head -3 || true
  for _ in $(seq 1 60); do
    if shot "$T/a.png" && (( $(luma "$T/a.png") > 8 )); then title=1; break; fi
    sleep 3
  done
  [[ $title == 1 ]] || { echo "LOAD_TITLE_S=-1"; return 1; }
  echo "LOAD_TITLE_S=$(( $(date +%s) - t0 ))"
  sleep 5; shot "$T/title.png"

  local changed=0 prev="$T/title.png" k d dt l
  for k in $(seq 1 $(( SAMPLE_WAIT / 9 ))); do
    press_a || { echo "LodOS not in front, abort"; return 3; }
    sleep 8
    shot "$T/cur.png" || return 3
    d=$(diff "$prev" "$T/cur.png"); dt=$(diff "$T/title.png" "$T/cur.png"); l=$(luma "$T/cur.png")
    echo "sample $k step_diff=$d title_diff=$dt luma=$l"
    # animated (consecutive frames differ), not black, and past the title
    if python3 -c "import sys;sys.exit(0 if float('$d')>2 and float('$dt')>6 and $l>8 else 1)"; then
      changed=$((changed+1))
    else
      changed=0
    fi
    prev="$T/cur.png"
    (( changed >= 4 )) && { echo "LOAD_INGAME_S=$(( $(date +%s) - t0 ))"; echo "INGAME_REACHED=1"; return 0; }
  done
  echo "INGAME_REACHED=0"
  return 1
}

games=()
if [[ -n "${STEAM_TEST_APPID:-}" ]]; then
  games=("$STEAM_TEST_APPID")
else
  list=$(STEAM_LIST_ONLY=1 bash scripts/phone-steam-test.sh 2>/dev/null | sed -n 's/^steam:\([0-9]\{1,\}\)\t.*/\1/p' | sort -n)
  [[ -n "$list" ]] && mapfile -t games <<<"$list"
fi
[[ ${#games[@]} -gt 0 ]] || { echo "no installed Steam game"; exit 1; }

for appid in "${games[@]}"; do
  t0=$(date +%s)
  prof=$(steam_profile "$appid")
  "${ADB[@]}" shell am force-stop org.lodos.app >/dev/null 2>&1 || true
  sleep 2
  STEAM_TEST_APPID=$appid STEAM_TEST_PROFILE=$prof bash scripts/phone-steam-test.sh >"$T/launch.log" 2>&1 \
    || { tail -5 "$T/launch.log"; echo "appid=$appid launch failed"; continue; }
  if try_game; then exit 0; fi
  sleep 1
done
echo "no installed Steam game reached gameplay"; exit 1
