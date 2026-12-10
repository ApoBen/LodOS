#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T420: direct rootful Xwayland on headless lodos-wl; no desktop compositor in between.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
NO_MITSHM=0
PREFER_77=0
GAME_MODE=0
while [[ $# -gt 0 ]]; do
  case $1 in
    --game-mode) GAME_MODE=1 ;;
    --no-mitshm) NO_MITSHM=1; PREFER_77=1 ;;
    *) echo "usage: $0 --game-mode [--no-mitshm]" >&2; exit 2 ;;
  esac
  shift
done
[[ $GAME_MODE == 1 ]] || { echo "usage: $0 --game-mode [--no-mitshm]" >&2; exit 2; }

W=${PC_GAMEMODE_W:-720}; H=${PC_GAMEMODE_H:-1600}
TMO=${PC_GAMEMODE_TIMEOUT:-60}
OUT=$ROOT/build/pc-gamemode
PNG=$ROOT/docs/screens/T420-gamemode-x11.png
RFS=$ROOT/build/pc-rootfs
BASE=${XDG_RUNTIME_DIR:-}
[[ -n $BASE && -d $BASE && -w $BASE ]] || BASE=/tmp/lodos-run-$(id -u)
RUN=$BASE/lodos-gamemode
SOCK=lodos-wl
mkdir -p "$OUT" "$RUN" "$ROOT/docs/screens" "$RUN/guest-tmp"
mkdir -p "$RUN/guest-tmp/.X11-unix"
chmod 700 "$RUN"

if [[ ! -x $RFS/usr/bin/Xwayland || ! -x $RFS/usr/bin/xterm ]]; then
  echo "[pc-gamemode] guest missing Xwayland/xterm; running pc-guest setup" >&2
  bash scripts/pc-guest.sh setup >&2
fi
(cd native/lodos-wl && cargo build --release --features headless -q)
WL=$ROOT/native/lodos-wl/target/release/lodos-wl
CTL=$RUN/ctl
rm -f "$RUN/$SOCK" "$RUN/$SOCK.lock" "$OUT/fb.ppm" "$RUN/guest-tmp/.X1-lock" "$RUN/guest-tmp/.X11-unix/X1"
WL_PID='' X_PID='' APP_PID=''
stop_group() {
  local pid=$1
  [[ -n $pid ]] || return 0
  kill -TERM -- -"$pid" 2>/dev/null || true
  for _ in $(seq 40); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  kill -KILL -- -"$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
}
cleanup() {
  set +e
  stop_group "$APP_PID"
  stop_group "$X_PID"
  if [[ -n $WL_PID ]]; then kill -TERM "$WL_PID" 2>/dev/null || true; wait "$WL_PID" 2>/dev/null || true; fi
  rm -f "$RUN/$SOCK" "$RUN/$SOCK.lock" "$CTL" "$RUN/guest-tmp/.X1-lock" "$RUN/guest-tmp/.X11-unix/X1"
}
trap cleanup EXIT
trap 'exit 130' INT TERM
export EXTRA_BINDS="-b $RUN/guest-tmp:/tmp"
export XDG_RUNTIME_DIR=$RUN

LODOS_WL_WIDTH=$W LODOS_WL_HEIGHT=$H LODOS_WL_DUMP=$OUT/fb.ppm LODOS_WL_CTL=$CTL \
  "$WL" "$RUN/$SOCK" >"$OUT/lodos-wl.log" 2>&1 &
WL_PID=$!
for _ in $(seq 100); do [[ -S $RUN/$SOCK ]] && break; sleep 0.1; done
[[ -S $RUN/$SOCK ]] || { cat "$OUT/lodos-wl.log" >&2; echo "lodos-wl socket missing" >&2; exit 1; }

start_xwayland() {
  local display=$1; shift
  local ext_args=()
  [[ $NO_MITSHM == 1 ]] && ext_args=(-extension MIT-SHM)
  setsid bash -c '
    set -e
    guesttmp=$1; shift
    display=$1; shift
    bash scripts/pc-guest.sh run /usr/bin/env WAYLAND_DISPLAY=lodos-wl Xwayland "$display" "$@" \
      >"$guesttmp/T420-Xwayland.log" 2>&1 &
    xp=$!
    trap "kill -TERM $xp 2>/dev/null || true; wait $xp 2>/dev/null || true" EXIT INT TERM
    wait "$xp"
  ' _ "$RUN/guest-tmp" "$display" "$@" "${ext_args[@]}" &
  X_PID=$!
}
wait_x_socket() {
  for _ in $(seq 100); do
    kill -0 "$X_PID" 2>/dev/null || return 1
    # X11 unix socket :1 may already belong to the host desktop, so this
    # isolated guest uses Xwayland's TCP listener while retaining DISPLAY=:1.
    sleep 0.4
    kill -0 "$X_PID" 2>/dev/null && return 0
    sleep 0.1
  done
  return 1
}

GEOMETRY=fullscreen
DISPLAY_NO=:1
if [[ $PREFER_77 == 1 ]]; then DISPLAY_NO=:77; fi
start_xwayland "$DISPLAY_NO" -fullscreen -shm -noreset
if ! wait_x_socket && [[ $PREFER_77 == 0 ]]; then
  stop_group "$X_PID"; X_PID=
  # Xwayland uses an abstract AF_UNIX socket per display; another host session
  # can own :1 even when its filesystem socket is absent. Use a free display.
  DISPLAY_NO=:77
  start_xwayland "$DISPLAY_NO" -fullscreen -shm -noreset
  wait_x_socket || { echo "rootful Xwayland $DISPLAY_NO failed to start" >&2; cat "$RUN/guest-tmp/T420-Xwayland.log" >&2; exit 1; }
elif ! kill -0 "$X_PID" 2>/dev/null; then
  echo "rootful Xwayland $DISPLAY_NO failed to start" >&2; cat "$RUN/guest-tmp/T420-Xwayland.log" >&2; exit 1
fi

setsid bash scripts/pc-guest.sh run /usr/bin/env DISPLAY="$DISPLAY_NO" xterm \
  -title 'LodOS game mode T420' -bg white -fg black -geometry 60x80 \
  >"$OUT/xterm.log" 2>&1 &
APP_PID=$!
t0=$SECONDS
until grep -q 'new xdg_toplevel' "$OUT/lodos-wl.log"; do
  kill -0 "$APP_PID" 2>/dev/null || { cat "$OUT/xterm.log" >&2; exit 1; }
  [[ $((SECONDS-t0)) -lt $TMO ]] || { echo "timed out waiting for X11 window" >&2; cat "$OUT/lodos-wl.log" >&2; exit 1; }
  sleep 0.2
done
sleep "${PC_GAMEMODE_SETTLE:-2}"
n0=$(grep -c 'dumped PPM' "$OUT/lodos-wl.log" || true)
kill -USR1 "$WL_PID"
for _ in $(seq 100); do
  [[ $(grep -c 'dumped PPM' "$OUT/lodos-wl.log" || true) -gt $n0 ]] && break
  sleep 0.1
done
[[ -s $OUT/fb.ppm ]] || { echo "lodos-wl framebuffer dump missing" >&2; exit 1; }
python3 -I scripts/ppm2png.py "$OUT/fb.ppm" "$PNG"
if [[ ${PC_GAMEMODE_HOLD:-0} == 1 ]]; then
  echo "PC_GAMEMODE_HOLD=1 display=$DISPLAY_NO" >&2
  while :; do sleep 1; done
fi
printf 'GAME_MODE=1 XWAYLAND=1 X11_WINDOW=1 GEOMETRY=%s\n' "$GEOMETRY"
echo "Xwayland display: $DISPLAY_NO" >&2
