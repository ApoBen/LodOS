#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T273: nested phoc (real GPU, guest Mesa via surfaceless EGL) + foot into headless lodos-wl.
#   on  = LODOS_WLR_AHB=1: wlroots renders into lodos-wl AHB slots (udmabuf) and sends OP_PRESENT
#   off = LODOS_WLR_AHB=0: unchanged SHM readback path (patch 0001)
# Usage: pc-phoc-ahb.sh <on|off> <outdir>   -> <outdir>/phoc.log, <outdir>/frame.ppm, <outdir>/wl.log
set -euo pipefail
MODE=${1:?usage: pc-phoc-ahb.sh <on|off> <outdir>}; OUTDIR=${2:?usage: pc-phoc-ahb.sh <on|off> <outdir>}
case "$MODE" in on) AHB=1 ;; off) AHB=0 ;; *) echo "mode must be on|off" >&2; exit 2 ;; esac
ROOT=$(cd "$(dirname "$0")/.." && pwd); cd "$ROOT"
RFS=$ROOT/build/pc-rootfs; W=${PC_DESKTOP_W:-720}; H=${PC_DESKTOP_H:-1600}
RUN=/tmp/lodos-run-$(id -u)/lodos-phoc-ahb-$$; SOCK=lodos-phoc-ahb
mkdir -p "$OUTDIR" "$RUN" "$RFS/opt/lodos-wlr/lib"; chmod 700 "$RUN"; OUTDIR=$(cd "$OUTDIR" && pwd)
export XDG_RUNTIME_DIR="$RUN"   # pc-guest.sh binds it at /run/host-xdg
[ -x "$RFS/usr/bin/phoc" ] || { echo 'PC guest phoc missing; run scripts/pc-guest.sh setup' >&2; exit 1; }
grep -aq lodos_ahb_buffer_present build/wlroots-nodrm/libwlroots-0.18.so ||
  { echo 'wlroots lacks patch 0003; run scripts/pc-build-wlroots-nodrm-guest.sh' >&2; exit 1; }
cp build/wlroots-nodrm/libwlroots-0.18.so "$RFS/opt/lodos-wlr/lib/libwlroots-0.18.so"
(cd native/lodos-wl && cargo build --release --features headless -q)
WL=$ROOT/native/lodos-wl/target/release/lodos-wl
CTL=$RUN/ctl; WLOG=$OUTDIR/wl.log; GLOG=$OUTDIR/phoc.log

WL_PID=; G_PID=
stop_group() {
  local p=$1; [ -n "$p" ] || return 0
  kill -TERM -- -"$p" 2>/dev/null || kill -TERM "$p" 2>/dev/null || true
  for _ in $(seq 40); do kill -0 -- -"$p" 2>/dev/null || break; sleep 0.1; done
  kill -KILL -- -"$p" 2>/dev/null || true; wait "$p" 2>/dev/null || true
}
cleanup() { set +e; stop_group "$G_PID"; stop_group "$WL_PID"; rm -rf "$RUN"; }
trap cleanup EXIT INT TERM
fail() { echo "pc-phoc-ahb $MODE: $*" >&2; tail -30 "$GLOG" >&2; tail -10 "$WLOG" >&2; exit 1; }

setsid env LODOS_WL_WIDTH=$W LODOS_WL_HEIGHT=$H LODOS_WL_NO_DMABUF=1 LODOS_WL_CTL="$CTL" \
  LODOS_AHB_WSI_SOCK="$RUN/ahb.sock" LODOS_AHB_UDMABUF=1 "$WL" "$RUN/$SOCK" >"$WLOG" 2>&1 & WL_PID=$!
for _ in $(seq 100); do [ -S "$RUN/$SOCK" ] && [ -S "$RUN/ahb.sock" ] && break; sleep 0.05; done
[ -S "$RUN/ahb.sock" ] || fail 'lodos-wl did not start'

printf '[core]\nxwayland=false\n\n[output:WL-1]\nmode=%dx%d\nscale=1\n' "$W" "$H" >"$RFS/tmp/lodos-t273-phoc.ini"
cat >"$RFS/tmp/lodos-t273-foot.sh" <<'EOF'
#!/bin/sh
printf '\033[?25l\033[1mLodOS T273\033[0m  phoc AHB zero-copy\n'
for row in 0 1 2 3 4 5 6 7; do
  for col in 0 1 2 3 4 5 6 7; do printf '\033[48;5;%dm    ' $((row * 32 + col)); done
  printf '\033[0m\n'
done
exec sleep 100000
EOF
chmod 755 "$RFS/tmp/lodos-t273-foot.sh"
# Guest Mesa on the host render node (D22: no software renderer); same env for on/off except LODOS_WLR_AHB.
GENV=(WAYLAND_DISPLAY="$SOCK" G_MESSAGES_DEBUG=all WLR_BACKENDS=wayland WLR_RENDERER=gles2 WLR_RENDERER_ALLOW_SOFTWARE=1 WLR_NO_HARDWARE_CURSORS=1
  LODOS_WLR_NODRM=1 "LODOS_WLR_AHB=$AHB" LODOS_AHB_WSI_SOCK=/run/host-xdg/ahb.sock
  LD_LIBRARY_PATH=/opt/lodos-wlr/lib)
setsid bash scripts/pc-guest.sh run /usr/bin/env "${GENV[@]}" \
  phoc -C /tmp/lodos-t273-phoc.ini -E 'foot /tmp/lodos-t273-foot.sh' >"$GLOG" 2>&1 & G_PID=$!

if [ "$AHB" = 1 ]; then READY='ZERO_COPY_PRESENT slot=[0-9]+'; else READY='LODOS_NODRM shm commit .*nonblack=[1-9]'; fi
for _ in $(seq 300); do
  grep -q 'new xdg_toplevel' "$WLOG" && grep -Eq "$READY" "$GLOG" && break
  kill -0 "$G_PID" 2>/dev/null || fail 'phoc exited'
  sleep 0.1
done
grep -Eq "$READY" "$GLOG" || fail "no '$READY' within 30s"
grep 'GL renderer:' "$GLOG" | tail -1
sleep "${PC_DESKTOP_WAIT:-5}"   # let foot draw
python3 -I tools/wlctl.py "$CTL" dump "$OUTDIR/frame.ppm"
echo "pc-phoc-ahb $MODE: $(grep -c 'ZERO_COPY_PRESENT slot=' "$GLOG" || true) zero-copy presents, frame $OUTDIR/frame.ppm"
if [ "$AHB" = 1 ]; then
  fence_count=$(grep -c 'AHB_FENCE_PRESENTS=1' "$GLOG" || true)
  finish_count=$(grep -c 'AHB_GLFINISH_PRESENTS=1' "$GLOG" || true)
  echo "AHB_FENCE_PRESENTS=$fence_count"
  echo "AHB_GLFINISH_PRESENTS=$finish_count"
fi
