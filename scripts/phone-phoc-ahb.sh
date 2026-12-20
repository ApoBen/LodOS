#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T289: phone zero-copy spike. Headless aarch64 lodos-wl (Android shell uid, AHB slots from dma_heap mtk_mm)
# + guest phoc gles2 on zink/PanVK + glmark2 (continuously redrawing GL client) for 10 s.
#   on  = LODOS_WLR_AHB=1 (OP_PRESENT of dma-buf slots)   off = LODOS_WLR_AHB=0 (SHM readback, patch 0001)
# Usage: phone-phoc-ahb.sh <on|off>. Logs: build/t289/<mode>/{phoc,wl}.log. Uses ANDROID_SERIAL only.
# FPS metric (both modes): glmark2's own "FPS:" of the 10 s build scene (client frames actually completed).
# Prints ZC_COUNT, FALLBACK, RENDERER, FPS_ON|FPS_OFF, PRESENT_RATE (phoc-log informational), CRASH.
set -euo pipefail
export LC_ALL=C
MODE=${1:?usage: phone-phoc-ahb.sh <on|off>}
case "$MODE" in on) AHB=1 ;; off) AHB=0 ;; *) echo "mode must be on|off" >&2; exit 2 ;; esac
source "$(dirname "$0")/phone-guest-lib.sh"

W=${PHONE_PHOC_W:-720}; H=${PHONE_PHOC_H:-1600}
HOST=/data/local/tmp/lodos/phone-phosh; RUN=$HOST/run        # bound into the guest as /run/host-xdg
GT=/tmp/lodos-t289; GTH=$RFS$GT
HEAP=${LODOS_AHB_DMAHEAP:-mtk_mm}
EXTRA_BINDS="-b $RUN:/run/host-xdg"; export EXTRA_BINDS
OUT=build/t289/$MODE; PNG=docs/screens/T289-zc-$MODE.png
mkdir -p "$OUT" docs/screens
rm -f "$OUT"/phoc.log "$OUT"/wl.log "$OUT"/frame.ppm

[ -f build/rs/arm64/lodos-wl ] || { echo 'build/rs/arm64/lodos-wl missing: bash scripts/build-rs.sh native/lodos-wl --features headless' >&2; exit 1; }
[ -s build/u2a/libunix2abstract.so ] || { echo 'build/u2a/libunix2abstract.so missing (T043)' >&2; exit 1; }

PID_WL=; GPID=
cleanup() {
  set +e
  [ -z "$PID_WL" ] || "${ADB[@]}" shell "kill $PID_WL" >/dev/null 2>&1
  [ -z "$GPID" ] || guest 'kill $(cat /tmp/lodos-t289/phoc.pid 2>/dev/null) 2>/dev/null; true' >/dev/null 2>&1
  [ -z "$GPID" ] || { sleep 1; kill "$GPID" 2>/dev/null; wait "$GPID" 2>/dev/null; }
}
trap cleanup EXIT INT TERM

# 1. Guest prerequisites (idempotent): patched wlroots (patch 0003), glmark2, u2a shim.
bash scripts/phone-wlroots-build.sh
"${ADB[@]}" shell "mkdir -p $HOST/bin $RUN $GTH $RFS/usr/local/lib/lodos && chmod 700 $RUN"
guest 'command -v glmark2-es2-wayland >/dev/null || { export DEBIAN_FRONTEND=noninteractive; apt-get update -q >/dev/null; apt-get install -y -q --no-install-recommends glmark2-es2-wayland >/dev/null; }; command -v glmark2-es2-wayland' | tail -1
"${ADB[@]}" push build/u2a/libunix2abstract.so "$RFS/usr/local/lib/lodos/libunix2abstract.so" >/dev/null
"${ADB[@]}" shell "chmod 755 $RFS/usr/local/lib/lodos/libunix2abstract.so"

# 2. Host: headless lodos-wl. Name must be lodos-wl (u2a maps it to @lodos-lodos-wl); AHB socket is abstract
# ('@' + the guest-visible path, which u2a rewrites to) because the shell uid cannot create path sockets.
"${ADB[@]}" shell am force-stop org.lodos.app >/dev/null 2>&1 || true
sleep 2
"${ADB[@]}" shell "rm -f $RUN/lodos-wl $RUN/lodos-wl.lock $RUN/lodos-wl.log $RUN/lodos-wl.pid $RUN/t289.ppm"
"${ADB[@]}" push build/rs/arm64/lodos-wl "$HOST/bin/lodos-wl" >/dev/null
"${ADB[@]}" shell "chmod 755 $HOST/bin/lodos-wl; XKB_CONFIG_ROOT=$RFS/usr/share/X11/xkb LODOS_WL_NO_DMABUF=1 LODOS_WL_WIDTH=$W LODOS_WL_HEIGHT=$H LODOS_WL_DUMP=$RUN/t289.ppm LODOS_AHB_WSI_SOCK=@/run/host-xdg/ahb.sock LODOS_AHB_DMAHEAP=$HEAP nohup $HOST/bin/lodos-wl $RUN/lodos-wl >$RUN/lodos-wl.log 2>&1 </dev/null & echo \$! >$RUN/lodos-wl.pid"
for _ in $(seq 50); do "${ADB[@]}" shell "grep -q 'listening on abstract @lodos-lodos-wl' $RUN/lodos-wl.log" 2>/dev/null && break; sleep .1; done
PID_WL=$("${ADB[@]}" shell "cat $RUN/lodos-wl.pid" | tr -d '\r')
"${ADB[@]}" shell "kill -0 $PID_WL" || { echo 'lodos-wl did not start' >&2; exit 1; }

# 3. Guest session: phoc -E wrapper (R59: client must start inside phoc's session).
printf '[core]\nxwayland=false\n\n[output:WL-1]\nmode=%dx%d\nscale=1\n' "$W" "$H" > "$OUT/phoc.ini"
"${ADB[@]}" push "$OUT/phoc.ini" "$GTH/phoc.ini" >/dev/null
cat > "$OUT/client.sh" <<'EOS'
#!/bin/sh
unset EGL_PLATFORM MESA_LOADER_DRIVER_OVERRIDE VK_ICD_FILENAMES  # phoc keeps surfaceless+zink; the client needs the wayland platform and, with no dma-buf in NODRM phoc, a wl_shm (swrast) path
export GALLIUM_DRIVER=llvmpipe LIBGL_ALWAYS_SOFTWARE=1
echo "T289_CLIENT_START"
glmark2-es2-wayland --fullscreen -b build:duration=10.0 2>&1 | sed 's/^/T289_GLMARK /'
echo "T289_CLIENT_DONE"
exec sleep 100000
EOS
cat > "$OUT/session.sh" <<EOS
#!/bin/sh
echo \$\$ > $GT/phoc.pid
export XDG_RUNTIME_DIR=/run/host-xdg WAYLAND_DISPLAY=lodos-wl
export WLR_BACKENDS=wayland WLR_NO_HARDWARE_CURSORS=1 WLR_RENDERER=gles2 LODOS_WLR_NODRM=1 WLR_RENDERER_ALLOW_SOFTWARE=1
export LODOS_PRESENT_LOG=1 LODOS_WLR_AHB=$AHB LODOS_AHB_WSI_SOCK=/run/host-xdg/ahb.sock
export GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json EGL_PLATFORM=surfaceless
export LODOS_U2A_PREFIX=/run/host-xdg LD_PRELOAD=/usr/local/lib/lodos/libunix2abstract.so
export LD_LIBRARY_PATH=/opt/wlr-lodos/lib:/usr/lib/aarch64-linux-gnu G_MESSAGES_DEBUG=all WLR_DEBUG=1
exec phoc -C $GT/phoc.ini -E $GT/client.sh
EOS
"${ADB[@]}" push "$OUT/client.sh" "$GTH/client.sh" >/dev/null
"${ADB[@]}" push "$OUT/session.sh" "$GTH/session.sh" >/dev/null
"${ADB[@]}" shell "chmod 755 $GTH/client.sh $GTH/session.sh; rm -f $GTH/phoc.log"
guest "cd /tmp && exec $GT/session.sh >$GT/phoc.log 2>&1" &
GPID=$!

phoc_log() { "${ADB[@]}" shell "cat $GTH/phoc.log 2>/dev/null" | tr -d '\r'; }
# 4. Wait for the client window, dump mid-run, wait for glmark2 to finish.
DUMPED=0; T_START=
for _ in $(seq 300); do
  S=$(phoc_log || true)
  if [ -z "$T_START" ] && grep -q 'T289_CLIENT_START' <<<"$S"; then T_START=$(date +%s); fi
  if [ "$DUMPED" = 0 ] && [ -n "$T_START" ] && [ $(( $(date +%s) - T_START )) -ge 6 ]; then
    "${ADB[@]}" shell "rm -f $RUN/t289.ppm; kill -USR1 $PID_WL"
    for _ in $(seq 50); do "${ADB[@]}" shell "test -s $RUN/t289.ppm" >/dev/null 2>&1 && break; sleep .2; done
    sleep 1; "${ADB[@]}" pull "$RUN/t289.ppm" "$OUT/frame.ppm" >/dev/null && python3 -I scripts/ppm2png.py "$OUT/frame.ppm" "$PNG"
    DUMPED=1
  fi
  grep -q 'T289_CLIENT_DONE' <<<"$S" && break
  kill -0 "$GPID" 2>/dev/null || break
  sleep 1
done
sleep 1
phoc_log > "$OUT/phoc.log" || true
"${ADB[@]}" shell "cat $RUN/lodos-wl.log" > "$OUT/wl.log" 2>/dev/null || true
CRASH=0
grep -qiE 'segmentation fault|core dumped|Failed to create server' "$OUT/phoc.log" && CRASH=1
"${ADB[@]}" shell "kill -0 $PID_WL" 2>/dev/null || CRASH=1
grep -q T289_CLIENT_DONE "$OUT/phoc.log" || CRASH=1

# 5. Metrics.
ZC=$(grep -c 'ZERO_COPY_PRESENT slot=' "$OUT/phoc.log" || true)
FB=0
if [ "$AHB" = 1 ] && grep -qE 'LODOS_WLR_AHB fallback|LODOS_WLR_AHB present failed' "$OUT/phoc.log"; then FB=1; fi
R=$(sed -n 's/.*GL renderer: //p' "$OUT/phoc.log" | tail -1)
FPS=$(sed -n 's/.*T289_GLMARK.*FPS: \([0-9][0-9.]*\).*/\1/p' "$OUT/phoc.log" | tail -1)
# informational: phoc-side present rate between first and last ZERO_COPY_PRESENT (on) / frame counter (off)
if [ "$AHB" = 1 ]; then
  PR=$(grep 'ZERO_COPY_PRESENT slot=' "$OUT/phoc.log" | awk '{for(i=1;i<=NF;i++) if($i ~ /^[0-9][0-9]:[0-9][0-9]:[0-9][0-9]\.[0-9]+:$/){split($i,t,/[:.]/); s=t[1]*3600+t[2]*60+t[3]+t[4]/1000; if(!a)a=s; b=s; n++}} END{if(n>1&&b>a) printf "%.1f", (n-1)/(b-a); else print "NA"}')
else
  PR=$(grep 'LODOS_NODRM shm commit frame=' "$OUT/phoc.log" | awk '{for(i=1;i<=NF;i++){ if($i ~ /^[0-9][0-9]:[0-9][0-9]:[0-9][0-9]\.[0-9]+:$/){split($i,t,/[:.]/); s=t[1]*3600+t[2]*60+t[3]+t[4]/1000} if($i ~ /^frame=/){f=substr($i,7)}} if(f==5 || (f%60==0 && f>=60)){if(!a){a=s;fa=f} b=s;fb=f}} END{if(b>a) printf "%.1f",(fb-fa)/(b-a); else print "NA"}')
fi
echo "ZC_COUNT=$ZC"
echo "FALLBACK=$FB"
echo "RENDERER=$R"
echo "PRESENT_RATE_$MODE=$PR (phoc log, informational)"
[ "$AHB" = 1 ] && echo "FPS_ON=${FPS:-0}" || echo "FPS_OFF=${FPS:-0}"
echo "CRASH=$CRASH"
echo "screenshot: $PNG (dumped=$DUMPED)"
