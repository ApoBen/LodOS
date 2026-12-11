#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T669: records every demo scene on the phone, hands-free. Each scene brings the guest app up and records it
# through scripts/lodos-screenrecord.sh (the only allowed recorder: privacy guard). Guest apps start the way
# the phosh grid starts them (desktop Exec= with the session env; same binds as phone-app-open-test.sh).
# usage: scripts/demo-shoot.sh --list | <scene|all> [--restore-hades]   (env: ANDROID_SERIAL)
# Clips go to docs/promo/clips/<scene>.mp4 (gitignored). Skipped scenes print SKIP, never fake clips.
set -uo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1
source orch/env.sh 2>/dev/null || true

ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=(-s "$ANDROID_SERIAL")
PKG=org.lodos.app
SCENES="launch grid console files kicad photocraft filmcraft bazaar blender game"
declare -A SECS=([launch]=12 [grid]=8 [console]=12 [files]=8 [kicad]=15 [photocraft]=12 [filmcraft]=12 [bazaar]=10 [blender]=20 [game]=30)
OUT=docs/promo/clips
HSAVE_SRC=build/demo/hades-save/Hades
HSAVE_REMOTE=/data/local/tmp/lodos/demo-hades
DATE=$(date +%Y%m%d)

[[ "${1:-}" == --list ]] && { echo "$SCENES"; exit 0; }

# -------------------------------------------------------- restore (trap) ---
# Phone rotation is forced to landscape for the shoot and put back on every exit.
prev_acc=$("${ADB[@]}" shell settings get system accelerometer_rotation 2>/dev/null | tr -d '\r')
prev_rot=$("${ADB[@]}" shell settings get system user_rotation 2>/dev/null | tr -d '\r')
restore_rot() {
  "${ADB[@]}" shell "settings put system accelerometer_rotation ${prev_acc:-1}" >/dev/null 2>&1 || true
  if [[ -z "$prev_rot" || "$prev_rot" == null ]]; then
    "${ADB[@]}" shell settings delete system user_rotation >/dev/null 2>&1 || true
  else
    "${ADB[@]}" shell "settings put system user_rotation $prev_rot" >/dev/null 2>&1 || true
  fi
}
trap restore_rot EXIT INT TERM

# ----------------------------------------------------- Hades save (game) ---
# hades-save.sh runs inside the app sandbox (run-as): backup the user's own save, or put the demo save in.
hades_save() {
  local mode=$1
  if [[ $mode == demo ]]; then
    "${ADB[@]}" shell mkdir -p "$HSAVE_REMOTE" >/dev/null
    "${ADB[@]}" push -q "$HSAVE_SRC" "$HSAVE_REMOTE/" >/dev/null || return 1
  fi
  local sh=$(mktemp)
  cat >"$sh" <<'SH'
set -eu
mode=$1; src=/data/local/tmp/lodos/demo-hades/Hades
base=files/gn/imagefs/home/xuser/.wine/drive_c/users
d=$(ls -d "$base"/*/Documents/Saved\ Games/Hades 2>/dev/null | head -1)
[ -n "$d" ] || d="$base/xuser/Documents/Saved Games/Hades"
if [ "$mode" = demo ]; then
  if ! ls -d "$d".bak-* >/dev/null 2>&1; then
    [ -d "$d" ] && cp -r "$d" "$d.bak-$(date +%Y%m%d%H%M%S)"
  fi
  rm -rf "$d"; mkdir -p "$d"; cp -r "$src/." "$d/"
else
  b=$(ls -d "$d".bak-* 2>/dev/null | tail -1)
  [ -n "$b" ] || { echo "no backup of the user save"; exit 1; }
  rm -rf "$d"; mv "$b" "$d"
fi
echo "hades save: $mode ok"
SH
  "${ADB[@]}" push -q "$sh" /data/local/tmp/lodos/demo-hades-save.sh >/dev/null; rm -f "$sh"
  "${ADB[@]}" shell "run-as $PKG sh /data/local/tmp/lodos/demo-hades-save.sh $mode" | tr -d '\r'
}

if [[ "${1:-}" == --restore-hades ]]; then
  hades_save restore
  exit $?
fi

# ------------------------------------------------------- guest (grid-like) ---
# Same binds and session env as phone-app-open-test.sh's guest(): apps see the desktop's sockets and GPU.
guest_init() {
  local pkgdump nlib code
  pkgdump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
  nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$pkgdump" | head -1)
  if [[ -z "$nlib" ]]; then code=$(sed -n 's/.*codePath=//p' <<<"$pkgdump" | head -1); nlib="$code/lib"; fi
  base=/data/user/0/$PKG
  GB="$nlib/arm64/libtawcroot.so -i 1000:1000 -r $base/files/rootfs -b /dev:/dev -b $base/files/shm:/dev/shm -b /proc:/proc -b /sys:/sys -b $base/files/run:/run/lodos -b $base/files/display:/run/lodos-host -b $base/files/gpu/panvk:/opt/lodos-gpu/panvk"
}
guest() {
  local b64
  b64=$(printf '%s' "$1" | base64 -w0)
  timeout 60 "${ADB[@]}" shell "run-as $PKG sh -c \"exec $GB -- /usr/bin/env -i HOME=/home/lodos USER=lodos PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin TERM=xterm-256color LANG=C.UTF-8 XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/lodos/session_bus FLATPAK_BWRAP=/usr/local/bin/lodos-bwrap /bin/bash -c 'echo $b64 | base64 -d | /bin/bash'\"" < /dev/null 2>&1 | tr -d '\r'
}
# Runs guest shell $1 detached with the phosh session env (as the grid starts apps); prints STARTED or MISSING.
# $1 gets the env array E=() in front; it must not contain single quotes.
detach() {
  guest "
E=(); pid=\$(pgrep -x phosh | head -1)
if [ -n \"\$pid\" ]; then while IFS= read -r l; do [ -n \"\$l\" ] && E+=(\"\$l\"); done < <(tr '\\0' '\\n' < /proc/\$pid/environ); fi
cd /home/lodos 2>/dev/null || cd /
$1
echo STARTED
"
}
# Grid app by .desktop file glob (looked up in the guest): desk <glob> [extra args]
desk() {
  detach "
f=\$(ls /usr/share/applications/$1 /usr/local/share/applications/$1 /home/lodos/.local/share/flatpak/exports/share/applications/$1 /var/lib/flatpak/exports/share/applications/$1 2>/dev/null | head -1)
[ -n \"\$f\" ] || { echo MISSING; exit 0; }
ex=\$(sed -n 's/^Exec=//p' \"\$f\" | head -1 | sed -E 's/%[fFuUdDnNivckm]//g')
setsid env -i \"\${E[@]:-HOME=/home/lodos}\" bash -c \"\$ex ${2:-}\" >/dev/null 2>&1 < /dev/null &
"
}
# Types a line into the focused app (spaces as %s for input text).
typeline() { "${ADB[@]}" shell "input text '$(sed 's/ /%s/g' <<<"$1")'"; "${ADB[@]}" shell input keyevent KEYCODE_ENTER; }
close_apps() {
  guest "pkill -x kgx; pkill -x nautilus; pkill -x mousepad; pkill -x pcbnew; pkill -x blender; pkill -f artcraft; pkill -f '/app/bin/'; true" >/dev/null
}
landscape() {
  "${ADB[@]}" shell "settings put system accelerometer_rotation 0; settings put system user_rotation 1" >/dev/null
}
rec() { bash scripts/lodos-screenrecord.sh "$OUT/$1.mp4" "${SECS[$1]}"; }

# ------------------------------------------------------------- one scene ---
run_scene() {
  local s=$1 res
  mkdir -p "$OUT"
  # launch: rotate while recording, a static screen gives screenrecord no frames (ffprobe N/A)
  [[ $s == launch ]] || landscape
  case $s in
    launch)
      "${ADB[@]}" shell input keyevent KEYCODE_HOME; sleep 2
      "${ADB[@]}" shell am start -W -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -n "$PKG/.MainActivity" >/dev/null
      ( sleep 3; landscape ) & rec launch ;;
    grid)
      "${ADB[@]}" shell "input swipe 610 1050 610 430 300" >/dev/null; sleep 2; rec grid ;;
    console)
      res=$(desk org.gnome.Console.desktop); [[ $res == *STARTED* ]] || { echo "SKIP console: Console not installed"; return; }
      sleep 6; ( typeline "fastfetch; echo; id; uname -r" ) & rec console; close_apps ;;
    files)
      res=$(desk org.gnome.Nautilus.desktop); [[ $res == *STARTED* ]] || { echo "SKIP files: Files not installed"; return; }
      guest "printf 'LodOS demo\n' > /home/lodos/demo.txt" >/dev/null
      ( sleep 4; desk org.xfce.mousepad.desktop /home/lodos/demo.txt >/dev/null ) &
      rec files; close_apps ;;
    kicad)
      res=$(detach 'board=$(ls /usr/share/kicad/demos/*/*.kicad_pcb 2>/dev/null | head -1); [ -n "$board" ] || { echo MISSING; exit 0; }; setsid env -i "${E[@]:-HOME=/home/lodos}" pcbnew "$board" >/dev/null 2>&1 </dev/null &')
      [[ $res == *STARTED* ]] || { echo "SKIP kicad: no KiCad demo board or pcbnew"; return; }
      sleep 8; rec kicad; close_apps ;;
    photocraft|filmcraft)
      local pat; [[ $s == photocraft ]] && pat='*photo*craft*.desktop' || pat='*film*craft*.desktop'
      res=$(desk "$pat"); [[ $res == *STARTED* ]] || { echo "SKIP $s: ArtCraft $s app not installed (T668)"; return; }
      sleep 8; rec "$s"; close_apps ;;
    bazaar)
      res=$(desk '*Bazaar*.desktop'); [[ $res == *STARTED* ]] || { echo "SKIP bazaar: Bazaar not installed"; return; }
      sleep 6; rec bazaar; close_apps ;;
    blender)
      res=$(desk 'org.blender.Blender.desktop'); [[ $res == *STARTED* ]] || { echo "SKIP blender: Blender not installed"; return; }
      sleep 10; rec blender; close_apps ;;
    game)
      : "${HADES_EXE:?set HADES_EXE in orch/local/env}"
      hades_save demo || { echo "SKIP game: could not put the Hades demo save in"; return; }
      "${ADB[@]}" shell am start -W -n "$PKG/.GameActivity" --es exe "$HADES_EXE" >/dev/null
      sleep 25; echo "PLAY NOW"; rec game
      "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true ;;
  esac
}

# ------------------------------------------------------------------ main ---
guest_init
target=${1:-}
[[ -n "$target" ]] || { echo "usage: $0 --list | <scene|all> [--restore-hades]" >&2; exit 2; }
if [[ $target == all ]]; then
  echo "Checklist: Do Not Disturb ON, phone charging, LodOS desktop running."
  read -r -p "Press Enter to start: " _
  list=$SCENES
else
  grep -qw "$target" <<<"$SCENES" || { echo "unknown scene: $target (see --list)" >&2; exit 2; }
  list=$target
fi
for s in $list; do
  echo "== scene $s (${SECS[$s]}s)"
  run_scene "$s"
done
echo "DEMO_SHOOT=done"
