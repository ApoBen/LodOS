#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: test Mesa software WSI on no-MIT-SHM X with retained GPU rendering (T423)
# Test Mesa software WSI on no-MIT-SHM X with retained GPU rendering (T423)
# Usage: DISPLAY=:77 MESA_VK_WSI_DEBUG=sw vkcube --wsi xcb --c 300
# Needs: pc (guest X), gpu (host Vulkan)
# T423: prove host Mesa software WSI presents on no-MIT-SHM X while retaining GPU rendering.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
RUN_BASE=${XDG_RUNTIME_DIR:-}
[[ -n $RUN_BASE && -d $RUN_BASE && -w $RUN_BASE ]] || RUN_BASE=/tmp/lodos-run-$(id -u)
RUN=$RUN_BASE/lodos-gamemode
mkdir -p "$RUN/guest-tmp"
export EXTRA_BINDS="-b $RUN/guest-tmp:/tmp"
XWD=$RUN/guest-tmp/T423-swwsi.xwd
HOST_XDIR=/tmp/.X11-unix
HOST_XSOCK=$HOST_XDIR/X77
GAME_PID=
cleanup() {
  set +e
  [[ -L $HOST_XSOCK && $(readlink "$HOST_XSOCK") == "$RUN/guest-tmp/.X11-unix/X77" ]] && rm -f "$HOST_XSOCK"
  [[ -n $GAME_PID ]] && kill -TERM "$GAME_PID" 2>/dev/null || true
  if [[ -n $GAME_PID ]]; then
    for _ in $(seq 50); do kill -0 "$GAME_PID" 2>/dev/null || break; sleep 0.1; done
    kill -KILL "$GAME_PID" 2>/dev/null || true
    wait "$GAME_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT INT TERM
rm -f "$XWD" docs/screens/T423-swwsi.png
PC_GAMEMODE_HOLD=1 PC_GAMEMODE_TIMEOUT=${PC_GAMEMODE_TIMEOUT:-60} bash scripts/pc-gamemode.sh --game-mode --no-mitshm >"$RUN/T423-gamemode.log" 2>&1 &
GAME_PID=$!
EXT_RAW=
for _ in $(seq 120); do
  kill -0 "$GAME_PID" 2>/dev/null || { cat "$RUN/T423-gamemode.log" >&2; exit 1; }
  if [[ -S $RUN/guest-tmp/.X11-unix/X77 ]]; then
    mkdir -p "$HOST_XDIR"
    if [[ ! -e $HOST_XSOCK && ! -L $HOST_XSOCK ]]; then ln -s "$RUN/guest-tmp/.X11-unix/X77" "$HOST_XSOCK"; fi
    if EXT_RAW=$(DISPLAY=:77 xdpyinfo -queryExtensions 2>/dev/null); then break; fi
  fi
  sleep 0.5
done
[[ -n $EXT_RAW ]] || { cat "$RUN/T423-gamemode.log" >&2; echo 'X display :77 did not become available to host' >&2; exit 1; }
EXT=$(printf '%s\n' "$EXT_RAW" | awk '/number of extensions:/ {n=$4; next} n>0 {print $1; n--}' | paste -sd, -)
echo "EXT=$EXT"
set +e
T0=$(date +%s.%N)
DISPLAY=:77 MESA_VK_WSI_DEBUG=sw vkcube --wsi xcb --c 300 >"$RUN/T423-vkcube.log" 2>&1
RC=$?
T1=$(date +%s.%N)
set -e
ELAPSED=$(awk -v a="$T0" -v b="$T1" 'BEGIN {print b-a}')
FPS=$(awk -v e="$ELAPSED" -v rc="$RC" 'BEGIN {if(e>0 && rc==0) printf "%.2f",300/e; else print "0"}')
DEVICE=$(grep -iE 'Selected GPU|deviceName|GPU' "$RUN/T423-vkcube.log" | head -1 | sed -E 's/^[[:space:]]*//; s/[[:space:]]+/ /g' || true)
echo "DEVICE=$DEVICE"
echo "FRAMES=300"
echo "FPS=$FPS"
echo "RC=$RC"
# Capture Xwayland root through its guest xwd binary into the host-bound tmp directory.
if ! scripts/pc-guest.sh run /usr/bin/env DISPLAY=:77 xwd -root -silent -out /tmp/T423-swwsi.xwd >"$RUN/T423-xwd.log" 2>&1; then
  cat "$RUN/T423-xwd.log" >&2
  echo 'xwd capture failed' >&2
  exit 1
fi
convert "$XWD" docs/screens/T423-swwsi.png
[[ -s docs/screens/T423-swwsi.png ]] || { echo 'screenshot missing' >&2; exit 1; }
[[ $RC == 0 ]] || exit "$RC"
