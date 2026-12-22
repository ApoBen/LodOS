#!/usr/bin/env bash
# T483: in-game Android back opens the game menu (game keeps running); menu "Oyundan çık" + "Çık" ends the game.
# Also checks PAUSED_ON_BACKGROUND=1 (game threads stopped while app is in background, running after return).
# Usage: scripts/phone-back-guard-test.sh   (env: HADES_EXE in orch/local/env; ANDROID_SERIAL)
# Needs: phone with a staged game (run scripts/phone-gamemode-test.sh once first).
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh

: "${HADES_EXE:?set HADES_EXE in orch/local/env}"
PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
REMOTE_DIR=/data/local/tmp/lodos/T483
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
TMPDIR=$(mktemp -d)
LOG_PID=

cleanup() {
  set +e
  [[ -n "$LOG_PID" ]] && kill "$LOG_PID" 2>/dev/null || true
  rm -rf "$TMPDIR"
  "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

./android/gradlew -p android --console=plain :app:assembleDebug </dev/null
"${ADB[@]}" install -r "$APK" >/dev/null
"${ADB[@]}" shell "run-as $PKG test -x files/gn/imagefs/opt/wine/bin/wine" || { echo 'Game stage missing; run scripts/phone-gamemode-test.sh first' >&2; exit 1; }

top_activity() {
  "${ADB[@]}" shell "dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity=|mResumedActivity:' | head -1" | tr -d '\r'
}

dump_ui() {
  local remote="$REMOTE_DIR/$1" local_xml="$TMPDIR/$1"
  for _ in $(seq 1 5); do
    if "${ADB[@]}" shell uiautomator dump "$remote" >/dev/null 2>&1; then
      "${ADB[@]}" pull "$remote" "$local_xml" >/dev/null 2>&1 && [[ -s "$local_xml" ]] && { echo "$local_xml"; return 0; }
    fi
    sleep 1
  done
  return 1
}

# Prints the center of the first node whose text equals $2 (Buttons preferred); exit 1 if absent.
text_center() {
  python3 - "$1" "$2" <<'PY'
import re, sys, xml.etree.ElementTree as ET
xml_path, want = sys.argv[1], sys.argv[2]
BOUNDS_RE = re.compile(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]')
nodes = [n for n in ET.parse(xml_path).getroot().iter('node') if n.attrib.get('text') == want]
nodes.sort(key=lambda n: n.attrib.get('class') != 'android.widget.Button')
for n in nodes:
    m = BOUNDS_RE.match(n.attrib.get('bounds', ''))
    if m and int(m.group(3)) > int(m.group(1)) and int(m.group(4)) > int(m.group(2)):
        x1, y1, x2, y2 = map(int, m.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        sys.exit(0)
sys.exit(1)
PY
}

hades_alive() { "${ADB[@]}" shell "ps -ef | grep -qi '[H]ades\.exe'"; }

# Stopped-state check: all threads of the Hades process in T (stopped) state.
hades_all_stopped() {
  "${ADB[@]}" shell 'for p in $(ps -ef | grep -i "[H]ades\.exe" | awk "{print \$2}"); do cat /proc/$p/task/*/stat 2>/dev/null; done' \
    | awk '{ s=$3; if (s != "T" && s != "t") running++; n++ } END { exit (n > 0 && running == 0) ? 0 : 1 }'
}

# 1. Seed the game and go to the game-mode launcher (same flow as phone-gamemode-test.sh).
"${ADB[@]}" shell mkdir -p "$REMOTE_DIR"
"${ADB[@]}" shell am force-stop "$PKG"
"${ADB[@]}" shell am start -W -n "$PKG/.MainActivity" --es add_exe "$HADES_EXE" --es add_name "Hades" >/dev/null
sleep 1
"${ADB[@]}" shell am force-stop "$PKG"
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start -W -n "$PKG/.MainActivity" >/dev/null
sleep 2
read -r X Y <<<"$(text_center "$(dump_ui ui_menu.xml)" 'Oyun Modu' || text_center "$TMPDIR/ui_menu.xml" 'Game Mode')" || { echo 'Oyun Modu not found' >&2; exit 1; }
"${ADB[@]}" shell input tap "$X" "$Y"
sleep 2
read -r X Y <<<"$(text_center "$(dump_ui ui_launcher.xml)" 'Oyna' || text_center "$TMPDIR/ui_launcher.xml" 'Play')" || { echo 'Hades play button not found' >&2; exit 1; }

"${ADB[@]}" logcat -v time -s T410-Hades:I '*:S' > "$TMPDIR/game.log" &
LOG_PID=$!
"${ADB[@]}" shell input tap "$X" "$Y"

game_started=0
for _ in $(seq 1 90); do
  if [[ "$(top_activity)" == *"$PKG/.GameActivity"* ]] && hades_alive; then game_started=1; break; fi
  sleep 1
done
[[ "$game_started" -eq 1 ]] || { tail -20 "$TMPDIR/game.log" >&2; echo 'GameActivity/Hades.exe did not start' >&2; exit 1; }
sleep 20  # let the guest settle before probing back

# 2. Android back once: menu must open, game must stay alive.
"${ADB[@]}" shell input keyevent KEYCODE_BACK
menu_ok=0
for _ in $(seq 1 10); do
  if grep -q 'IN_GAME_MENU=1' "$TMPDIR/game.log" && text_center "$(dump_ui ui_game_menu.xml)" 'Oyundan çık' >/dev/null 2>&1; then menu_ok=1; break; fi
  sleep 1
done
[[ "$menu_ok" -eq 1 ]] || { tail -20 "$TMPDIR/game.log" >&2; echo 'Back did not open the in-game menu' >&2; exit 1; }
hades_alive || { echo 'Game died on back' >&2; exit 1; }
[[ "$(top_activity)" == *"$PKG/.GameActivity"* ]] || { echo 'GameActivity left the foreground on back' >&2; exit 1; }
echo "BACK_KEEPS_GAME=1"

# 3. Background (home) -> game threads stopped; return -> running again.
"${ADB[@]}" shell input keyevent KEYCODE_HOME
sleep 3
if hades_all_stopped; then bg_stopped=1; else bg_stopped=0; fi
"${ADB[@]}" shell am start -n "$PKG/.GameActivity" >/dev/null 2>&1 || true
sleep 3
if [[ "$bg_stopped" -eq 1 ]] && ! hades_all_stopped && hades_alive; then echo "PAUSED_ON_BACKGROUND=1"; fi

# 4. Menu -> "Oyundan çık" -> "Çık": game processes must end.
"${ADB[@]}" shell am start -n "$PKG/.GameActivity" >/dev/null 2>&1 || true
sleep 1
read -r X Y <<<"$(text_center "$(dump_ui ui_game_menu.xml)" 'Oyundan çık')" || { echo 'exit menu item not found (menu closed?)' >&2; exit 1; }
"${ADB[@]}" shell input tap "$X" "$Y"
sleep 1
read -r X Y <<<"$(text_center "$(dump_ui ui_confirm.xml)" 'Çık')" || { echo 'confirm Çık button not found' >&2; exit 1; }
"${ADB[@]}" shell input tap "$X" "$Y"

exit_ok=0
for _ in $(seq 1 30); do
  if grep -q 'GAME_EXIT_CONFIRMED=1' "$TMPDIR/game.log" && ! hades_alive; then exit_ok=1; break; fi
  sleep 1
done
[[ "$exit_ok" -eq 1 ]] || { tail -20 "$TMPDIR/game.log" >&2; echo 'Game processes still alive after confirmed exit' >&2; exit 1; }
echo "EXIT_CONFIRMED=1"
