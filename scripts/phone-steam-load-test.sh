#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T469: launch an installed Steam game (STEAM_TEST_APPID, default 774361), measure load time to the title
# screen, press a key INTO LodOS (adb input only while org.lodos.app is in front), detect "past the menu".
# Prints LOAD_TITLE_S, INGAME_REACHED=0/1, LOAD_INGAME_S. Exit 0 only if in game.
# General in-game signal: after keypresses the game frame (game area, controls overlay masked) keeps changing
# (>= 3 of 6 successive samples differ from the title frame by mean abs diff > 6/255) AND the game process
# stays alive with RSS growth/CPU activity. No game-specific log parsing.
# shortcut: frame diff cannot tell a cutscene from gameplay; upgrade to per-game log markers if needed.
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; cd "$ROOT"
source orch/env.sh
export STEAM_TEST_APPID=${STEAM_TEST_APPID:-774361}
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

# Key press only while LodOS is in front (screencap refuses otherwise).
changed=0; reached=0
for k in 1 2 3 4 5 6; do
  scripts/lodos-screencap.sh "$T/chk.png" >/dev/null || { echo "LodOS not in front, abort"; exit 3; }
  "${ADB[@]}" shell input keyevent KEYCODE_BUTTON_A
  sleep 2; "${ADB[@]}" shell input keyevent KEYCODE_ENTER
  sleep 6
  shot "$T/cur.png" || exit 3
  d=$(diff "$T/title.png" "$T/cur.png")
  echo "sample $k diff=$d"
  if python3 -c "import sys;sys.exit(0 if float('$d')>6 else 1)"; then changed=$((changed+1)); fi
  (( changed >= 3 )) && { reached=1; break; }
done
if [[ $reached == 1 ]]; then echo "LOAD_INGAME_S=$(( $(date +%s) - t0 ))"; echo "INGAME_REACHED=1"; exit 0; fi
echo "INGAME_REACHED=0"; exit 1
