#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: UI smoothness - scroll gtk4-demo listview_colors in the running desktop with the session's own env
#          (copied from phosh) and report compositor present fps per GSK renderer.
# Usage: scripts/phone-ui-fps.sh [renderer...]   (default: cairo ngl)
# Needs: phone, desktop running, screen on. Non-destructive (starts/kills only gtk4-demo).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; cd "$ROOT"
source orch/env.sh >/dev/null 2>&1; source scripts/lib/app-guest.sh
ADBC=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADBC+=(-s "$ANDROID_SERIAL")
for r in "${@:-cairo ngl}"; do
  for rr in $r; do
    GT=30 app_guest "pkill -x gtk4-demo; env \$(tr '\0' '\n' < /proc/\$(pgrep -x phosh)/environ | grep -vE '^(GSK_RENDERER|_)=' | tr '\n' ' ') GSK_RENDERER=$rr setsid gtk4-demo --run=listview_colors </dev/null >/tmp/ui-fps-$rr.log 2>&1 &" >/dev/null
    sleep 7
    # warm-up pass: the first frames after launch compile shaders and skew ngl low
    "${ADBC[@]}" shell "for i in 1 2 3; do input swipe 600 2200 600 900 300; done"
    # no logcat -c: it erased lodos-wl disconnect evidence (12-20); read only lines after $t0
    t0=$("${ADBC[@]}" shell 'date "+%m-%d %H:%M:%S.000"' | tr -d '\r')
    "${ADBC[@]}" shell "for i in 1 2 3 4 5 6 7 8; do input swipe 600 2200 600 900 300; sleep 0.1; done"
    fps=$("${ADBC[@]}" logcat -d -T "$t0" -s LODOS_WL | awk -F'present_rate=|fps' '/present_rate=/{v=$2+0; if(v>5){s+=v;n++}} END{if(n) printf "%.1f",s/n; else print 0}')
    echo "UI_SCROLL_FPS renderer=$rr fps=$fps"
  done
done
GT=20 app_guest "pkill -x gtk4-demo" >/dev/null
