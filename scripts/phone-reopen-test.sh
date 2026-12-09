#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# 20 close/reopen cycles of DisplayActivity, measure reopen time
# Usage: ./phone-reopen-test.sh (back/home/force-stop/rotate cycles, prints REOPEN_* metrics)
# Needs: phone, adb, ADB_SERIAL environment, org.lodos.app installed
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# 20 close/reopen cycles of DisplayActivity, measure reopen time
# Usage: ./phone-reopen-test.sh (back/home/force-stop/rotate cycles, prints REOPEN_* metrics)
# Needs: phone, adb, ADB_SERIAL environment, org.lodos.app installed

start_desktop() { "${ADB[@]}" shell am start -n "$PKG/.DisplayActivity" --es client session >/dev/null 2>&1 || true; }

# Non-black = mean luma > 15 on a lodos-wl screencap (privacy: only via lodos-screencap.sh).
luma_ok() {
  local f="$OUT/s.png"
  scripts/lodos-screencap.sh "$f" 2>/dev/null || return 1
  python3 -c "import sys;from PIL import Image,ImageStat;sys.exit(0 if ImageStat.Stat(Image.open(sys.argv[1]).convert('L')).mean[0]>15 else 1)" "$f"
}

# Action per cycle index: mixes the ways a user closes LodOS.
do_close() {
  case $1 in
    0|5|10|15) "${ADB[@]}" shell input keyevent KEYCODE_BACK; sleep 2 ;;                       # Back
    1|6|11|16) "${ADB[@]}" shell input keyevent KEYCODE_HOME; sleep 2 ;;                       # Home (then icon/relaunch)
    2|7|12|17) "${ADB[@]}" shell input keyevent KEYCODE_HOME; sleep 2                          # screen off/on
               "${ADB[@]}" shell input keyevent KEYCODE_SLEEP; sleep 6
               "${ADB[@]}" shell input keyevent KEYCODE_WAKEUP; sleep 1 ;;
    3|8|13|18) "${ADB[@]}" shell am force-stop "$PKG"; sleep 1 ;;                               # force-stop
    4|9|14|19) "${ADB[@]}" shell am force-stop "$PKG"; sleep 1 ;;                               # fast reopen (<2 s)
    *) "${ADB[@]}" shell cmd window user-rotation lock 1; sleep 2
       "${ADB[@]}" shell cmd window user-rotation free; sleep 2 ;;                              # rotate
  esac
}

cycles=0; black=0; max_ms=0
start_desktop; sleep 5
for i in $(seq 0 19); do
  do_close "$i"
  t0=$(date +%s%3N)
  start_desktop
  ok=0
  while :; do
    if luma_ok; then ok=1; break; fi
    now=$(date +%s%3N)
    (( now - t0 >= LIMIT_MS )) && break
    sleep 1
  done
  ms=$(( $(date +%s%3N) - t0 ))
  cycles=$((cycles + 1))
  if [[ $ok -eq 1 ]]; then
    (( ms > max_ms )) && max_ms=$ms
  else
    black=$((black + 1)); (( max_ms < LIMIT_MS )) && max_ms=$LIMIT_MS
  fi
  echo "cycle $i ok=$ok ms=$ms" >&2
done

echo "REOPEN_CYCLES=$cycles"
echo "REOPEN_BLACK=$black"
echo "REOPEN_MAX_MS=$max_ms"
