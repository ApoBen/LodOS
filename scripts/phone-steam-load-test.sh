#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T469: launch an installed Steam game (STEAM_TEST_APPID, default 774361), measure load time to the title
# screen, press a key INTO LodOS (adb input only while org.lodos.app is in front), detect "past the menu".
# Prints LOAD_TITLE_S, INGAME_REACHED=0/1, LOAD_INGAME_S. Exit 0 only if in game.
# General in-game signal: after keypresses the game frame (game area, controls overlay masked) keeps changing
# (>= 4 successive samples where consecutive frames differ (animation) AND the frame differs from the title and is
# not black). A static/black or unchanged screen after the key press (hang/crash) never counts. No game-specific parsing.
# shortcut: frame diff cannot tell a cutscene from gameplay; upgrade to per-game log markers if needed.
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; cd "$ROOT"
source orch/env.sh
export STEAM_TEST_APPID=${STEAM_TEST_APPID:-774361}
# Blasphemous (Unity Mono) only runs with FEX STABILITY (TSO on); GameNative default is INTERMEDIATE too, so this is a per-game preset.
[[ "$STEAM_TEST_APPID" == 774361 ]] && export STEAM_TEST_PROFILE=${STEAM_TEST_PROFILE-'{"emulator":"FEXCore","fexcorePreset":"STABILITY"}'}
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
t0=$(date +%s)
bash scripts/phone-steam-test.sh >"$T/launch.log" 2>&1 || { tail -15 "$T/launch.log"; echo "launch failed"; exit 1; }
grep -E 'LAUNCHING' "$T/launch.log"
exename=$(grep -oP 'exe=\K\S+' "$T/launch.log" | head -1 || true)

# Game area = centre band; the gamepad overlay sits on the edges. Returns mean luma and writes a tiny raw crop.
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

# Title: centre content bright enough (> 8 mean) and stable-ish.
title=0
for _ in $(seq 1 60); do
  if shot "$T/a.png" && (( $(luma "$T/a.png") > 8 )); then title=1; break; fi
  sleep 3
done
[[ $title == 1 ]] || { echo "LOAD_TITLE_S=-1"; echo "INGAME_REACHED=0"; echo "no title frame"; exit 1; }
echo "LOAD_TITLE_S=$(( $(date +%s) - t0 ))"
sleep 5; shot "$T/title.png"

# Press LodOS's own on-screen A button (adb tap only while LodOS is in front; screencap refuses otherwise).
# adb keyevents do not reach the guest gamepad, the touch overlay does.
changed=0; reached=0; prev="$T/title.png"
for k in $(seq 1 14); do
  scripts/lodos-screencap.sh "$T/chk.png" >/dev/null || { echo "LodOS not in front, abort"; exit 3; }
  read -r W H < <(python3 -c 'import sys;from PIL import Image;print(*Image.open(sys.argv[1]).size)' "$T/chk.png")
  "${ADB[@]}" shell input tap $((W*876/1000)) $((H*524/1000))
  sleep 8
  shot "$T/cur.png" || exit 3
  d=$(diff "$prev" "$T/cur.png"); dt=$(diff "$T/title.png" "$T/cur.png"); l=$(luma "$T/cur.png")
  echo "sample $k step_diff=$d title_diff=$dt luma=$l"
  # animated (consecutive frames differ), not black, and not the title any more
  if python3 -c "import sys;sys.exit(0 if float('$d')>2 and float('$dt')>6 and $l>8 else 1)"; then changed=$((changed+1)); else changed=0; fi
  prev="$T/cur.png"; cp "$T/cur.png" "$T/prev.png"; prev="$T/prev.png"
  (( changed >= 4 )) && { reached=1; break; }
done
if [[ $reached == 1 ]]; then echo "LOAD_INGAME_S=$(( $(date +%s) - t0 ))"; echo "INGAME_REACHED=1"; exit 0; fi
echo "INGAME_REACHED=0"; exit 1
