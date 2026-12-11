#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T658: opens GNOME Console (org.gnome.Console.desktop) 5 times in a row through the
# same launch path as the phosh grid (phone-app-open-test.sh), and counts how many
# opens gave a live window and how many desktop stalls the logs recorded meanwhile.
# Stall signals: DisplayActivity DISPLAY_STALL / GPU_WATCHDOG warnings and ANR.
#
# Usage: bash scripts/phone-console-open-test.sh   (env: ANDROID_SERIAL)
# Output ends with: CONSOLE_OK=<ok>/5 NO_STALL=<0|1>   (log: orch/logs/console-open-<date>.txt)
set -uo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=(-s "$ANDROID_SERIAL")
APP=org.gnome.Console.desktop
N=${N:-5}
DATE=$(date +%Y%m%d-%H%M)
LOG="orch/logs/console-open-$DATE.txt"
mkdir -p orch/logs

stall_count() {
  "${ADB[@]}" logcat -d -v brief '*:W' 2>/dev/null \
    | grep -cE 'DISPLAY_STALL|GPU_WATCHDOG|ANR in' || true
}

echo "# T658 console open test $DATE app=$APP n=$N" >"$LOG"
OK=0
STALLS=0
for i in $(seq 1 "$N"); do
  before=$(stall_count)
  res=$(bash scripts/phone-app-open-test.sh "$APP" 2>&1 | grep -E '^(OK|NOWINDOW|DIED) ' | tail -1)
  after=$(stall_count)
  new=$((after - before))
  [[ "$res" == "OK $APP" ]] && OK=$((OK+1))
  STALLS=$((STALLS + new))
  echo "run $i: ${res:-NO_RESULT} new_stall_lines=$new" | tee -a "$LOG"
done

NO_STALL=1
[[ $STALLS -gt 0 ]] && NO_STALL=0
echo "CONSOLE_OK=$OK/$N NO_STALL=$NO_STALL" | tee -a "$LOG"
echo "CONSOLE_OK=$OK/$N NO_STALL=$NO_STALL"
