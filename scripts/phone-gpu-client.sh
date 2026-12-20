#!/usr/bin/env bash
# GPU (zink/PanVK) Wayland client vs NODRM phoc, zero-copy AHB; glmark2 gpu+sw runs.
# Usage: scripts/phone-gpu-client.sh  (env: ANDROID_SERIAL; GPU_CLIENT_ENV/GLMARK_BENCH/LODOS_WLR_AHB)
# Needs: phone gpu
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T316: GPU (zink/PanVK) Wayland client against NODRM phoc (patch 0004 linux-dmabuf v3), zero-copy AHB on.
# Derived from phone-phoc-ahb.sh (T289). One session: glmark2 (build scene, 10 s) on zink/PanVK, then with
# LIBGL_ALWAYS_SOFTWARE=1. DMABUF=1 iff the GPU run sent zwp_linux_buffer_params_v1 requests (WAYLAND_DEBUG=client).
# Prints CLIENT_RENDERER=, DMABUF=, FPS_GPU=, FPS_SW=, CRASH=, STALL_CAPTURED=. Logs build/t316/. Uses ANDROID_SERIAL only.
set -euo pipefail
export LC_ALL=C
source "$(dirname "$0")/phone-guest-lib.sh"
wait_dev() { timeout 180 "${ADB[@]}" wait-for-device; }
if [ "${PHONE_GPU_CLIENT_INNER:-0}" != 1 ]; then
  wait_dev
  log=$(mktemp)
  set +e
  PHONE_GPU_CLIENT_INNER=1 "$0" "$@" >"$log" 2>&1
  rc=$?
  retry=0
  if [ "$rc" -ne 0 ] && grep -qiE 'not found|device offline|no devices' "$log"; then
    retry=1
    wait_dev
    PHONE_GPU_CLIENT_INNER=1 "$0" "$@" >"$log" 2>&1
    rc=$?
  fi
  cat "$log"
  rm -f "$log"
  echo "ADB_RETRY=$retry"
  exit "$rc"
fi
SW_WSI=0; case " ${GPU_CLIENT_ENV:-} " in *MESA_VK_WSI_DEBUG=sw*) SW_WSI=1 ;; esac
if [ "$SW_WSI" = 1 ]; then
  PHOC_RENDERER=${PHONE_PHOC_RENDERER:-pixman}
  AHB=${LODOS_WLR_AHB:-0}
  GLMARK_BENCH=${GLMARK_BENCH:-desktop:effect=blur:blur-radius=5:passes=1:separable=true:windows=4:duration=10.0}
else
  PHOC_RENDERER=${PHONE_PHOC_RENDERER:-gles2}
  AHB=${LODOS_WLR_AHB:-1}
  GLMARK_BENCH=${GLMARK_BENCH:-build:duration=10.0}
fi
# This runner is also the acceptance entry point. Keep the guest on the kbase
# PanVK build, which supports dma-buf-backed BO export (the jim build does not).
PANVK_BUILD=${PANVK_BUILD:-build/panvk-kbase-glibc} bash scripts/phone-guest-panvk.sh

W=${PHONE_PHOC_W:-720}; H=${PHONE_PHOC_H:-1600}
HOST=/data/local/tmp/lodos/phone-phosh; RUN=$HOST/run        # bound into the guest as /run/host-xdg
SOCKET=lodos-wl-t316
GT=/tmp/lodos-t316-$$; GTH=$RFS$GT
HEAP=${LODOS_AHB_DMAHEAP:-mtk_mm}
AHB_SOCKET=/run/host-xdg/ahb-t316.sock
EXTRA_BINDS="-b $RUN:/run/host-xdg"; export EXTRA_BINDS
OUT=build/t316; PNG=docs/screens/T316-gpu-client.png
mkdir -p "$OUT" docs/screens
rm -f "$OUT"/phoc.log "$OUT"/wl.log "$OUT"/frame.ppm "$OUT"/stall_*.txt "$OUT"/bt_*.txt

# Other scripts rebuild lodos-wl without the headless feature (no SIGUSR1 handler: the mid-run dump kills it).
grep -qa 'dumped PPM' build/rs/arm64/lodos-wl 2>/dev/null || bash scripts/build-rs.sh native/lodos-wl --features headless >/dev/null
[ -s build/u2a/libunix2abstract.so ] || { echo 'build/u2a/libunix2abstract.so missing (T043)' >&2; exit 1; }
if [ native/unix2abstract/unix2abstract.c -nt build/u2a/libunix2abstract.so ]; then
  clang --target=aarch64-linux-gnu -O2 -Wall -fPIC -shared -nostdlib -fno-builtin -fuse-ld=lld \
    -o build/u2a/libunix2abstract.so native/unix2abstract/unix2abstract.c
fi

PID_WL=; GPID=
cleanup() {
  set +e
  [ -z "$PID_WL" ] || "${ADB[@]}" shell "kill $PID_WL" >/dev/null 2>&1
  [ -z "$GPID" ] || guest "kill \$(cat $GT/phoc.pid 2>/dev/null) 2>/dev/null; true" >/dev/null 2>&1
  [ -z "$GPID" ] || { sleep 1; kill "$GPID" 2>/dev/null; wait "$GPID" 2>/dev/null; }
}
trap cleanup EXIT INT TERM

# 1. Guest prerequisites (idempotent): patched wlroots (patch 0003), glmark2, u2a shim.
bash scripts/phone-wlroots-build.sh
bash scripts/phone-mesa-egl-build.sh
"${ADB[@]}" shell "mkdir -p $HOST/bin $RUN $GTH $RFS/usr/local/lib/lodos && chmod 700 $RUN"
guest 'command -v glmark2-es2-wayland >/dev/null || { export DEBIAN_FRONTEND=noninteractive; apt-get update -q >/dev/null; apt-get install -y -q --no-install-recommends glmark2-es2-wayland >/dev/null; }; command -v glmark2-es2-wayland' | tail -1
"${ADB[@]}" push build/u2a/libunix2abstract.so "$RFS/usr/local/lib/lodos/libunix2abstract.so" >/dev/null
"${ADB[@]}" shell "chmod 755 $RFS/usr/local/lib/lodos/libunix2abstract.so"

# 2. Host: headless lodos-wl. Use a task-specific abstract socket to coexist with an older desktop session.
# ('@' + the guest-visible path, which u2a rewrites to) because the shell uid cannot create path sockets.
"${ADB[@]}" shell am force-stop org.lodos.app >/dev/null 2>&1 || true
sleep 2
"${ADB[@]}" shell "rm -f $RUN/$SOCKET $RUN/$SOCKET.lock $RUN/$SOCKET.log $RUN/$SOCKET.pid $RUN/t316.ppm"
"${ADB[@]}" push build/rs/arm64/lodos-wl "$HOST/bin/$SOCKET" >/dev/null
"${ADB[@]}" shell "chmod 755 $HOST/bin/$SOCKET; XKB_CONFIG_ROOT=$RFS/usr/share/X11/xkb LODOS_WL_NO_DMABUF=1 LODOS_WL_WIDTH=$W LODOS_WL_HEIGHT=$H LODOS_WL_DUMP=$RUN/t316.ppm LODOS_AHB_WSI_SOCK=@$AHB_SOCKET LODOS_AHB_DMAHEAP=$HEAP nohup $HOST/bin/$SOCKET $RUN/$SOCKET >$RUN/$SOCKET.log 2>&1 </dev/null & echo \$! >$RUN/$SOCKET.pid"
for _ in $(seq 50); do "${ADB[@]}" shell "grep -q 'listening on abstract @lodos-lodos-wl-t316' $RUN/$SOCKET.log" 2>/dev/null && break; sleep .1; done
PID_WL=$("${ADB[@]}" shell "cat $RUN/$SOCKET.pid" | tr -d '\r')
"${ADB[@]}" shell "kill -0 $PID_WL" || { echo 'lodos-wl did not start' >&2; exit 1; }

# 3. Guest session: phoc -E wrapper (R59: client must start inside phoc's session).
printf '[core]\nxwayland=false\n\n[output:WL-1]\nmode=%dx%d\nscale=1\n' "$W" "$H" > "$OUT/phoc.ini"
"${ADB[@]}" push "$OUT/phoc.ini" "$GTH/phoc.ini" >/dev/null
cat > "$OUT/client.sh" <<'EOS'
#!/bin/sh
# phoc keeps surfaceless+zink; the client needs the wayland platform and zink on PanVK (dma-buf via linux-dmabuf v3).
unset EGL_PLATFORM
# Debian Mesa 25.0.7 EGL has no render node -> swrast/wl_shm; the patched Mesa 26.2.5 (patches/mesa/0001, LIBGL_KOPPER_DRI2) uses zink/kopper Vulkan WSI -> dma-buf.
export GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json
export EGL_PLATFORM=wayland LIBGL_KOPPER_DRI2=1
export LD_LIBRARY_PATH=/opt/mesa-lodos/lib:/usr/lib/aarch64-linux-gnu LIBGL_DRIVERS_PATH=/opt/mesa-lodos/lib
# Guest profiles may enable the sw WSI fallback globally for the desktop. The
# dmabuf acceptance run must exercise PanVK's default Wayland dma-buf path.
unset MESA_VK_WSI_DEBUG
[ "${SW_WSI:-0}" = 1 ] && export MESA_VK_WSI_DEBUG=sw
# Work around the known kbase SAME_VA CRC-init unmap fault in this PanVK build.
export PANVK_DEBUG=no_crc
[ -z "$GPU_CLIENT_ENV" ] || export $GPU_CLIENT_ENV
gm() { # $1 tag; wayland-debug lines ([ <ts>] ...) are counted, glmark2 output passes through
  # A kbase CSF device-loss can leave glmark2 blocked in a queue wait forever.
  # Bound each run at 45s (capturing thread wchan/syscall at 20s if still alive)
  # so the runner still collects its protocol trace, stall evidence, and software baseline.
  # No mkfifo: proot here silently creates no FIFO. Subshell pipeline + pid file instead.
  _pf="$T316_TMP/gm_$1.pid"; rm -f "$_pf"
  ( [ -s /usr/local/lib/lodos/libt385bt.so ] && [ "$1" = GPU ] && export LD_PRELOAD="$LD_PRELOAD:/usr/local/lib/lodos/libt385bt.so" T385_BT_OUT="$T316_TMP/bt_$1.txt"; WAYLAND_DEBUG=client glmark2-es2-wayland --fullscreen -b "$GLMARK_BENCH" 2>&1 & echo $! >"$_pf"; wait ) | tee "$T316_TMP/wl_$1.log" | awk -v t="$1" '/zwp_linux_buffer_params_v1/{n++} /zwp_linux_dmabuf_v1/ && !/params/ && d++<12{print "T316_WLDBG_" t " " $0} /^\[ *[0-9.]+\]/{ next } {print "T316_GLMARK_" t " " $0} END{print "T316_DMABUFREQ_" t "=" n+0}' &
  _ap=$!
  while [ ! -s "$_pf" ]; do sleep 0.1; done
  _pid=$(cat "$_pf")
  _t=0; _cap=0
  while kill -0 "$_pid" 2>/dev/null; do
    _st=$(sed -n 's/^State:[[:space:]]*\([A-Z]\).*/\1/p' "/proc/$_pid/status" 2>/dev/null) || true
    if [ -z "$_st" ] || [ "$_st" = Z ] || [ "$_st" = X ]; then break; fi
    if [ "$_t" -ge 20 ] && [ "$_cap" = 0 ]; then
      for _d in /proc/"$_pid"/task/*; do
        [ -d "$_d" ] || continue
        _tid=${_d##*/}
        _w=$(cat "$_d/wchan" 2>/dev/null | tr -d '\r\n') || true
        [ -n "$_w" ] || _w="?"
        _sc=$(cat "$_d/syscall" 2>/dev/null | tr -d '\r\n') || true
        [ -n "$_sc" ] || _sc="?"
        printf '%s %s %s\n' "$_tid" "$_w" "$_sc"
      done >"$T316_TMP/stall_$1.txt"
      for _f in /proc/"$_pid"/fd/*; do # fd table + sync_file/fdinfo (fence status) for the stalled client
        printf 'FD %s -> %s\n' "${_f##*/}" "$(readlink "$_f" 2>/dev/null)"
        case "$(readlink "$_f" 2>/dev/null)" in *sync_file*|*dmabuf*) sed 's/^/  /' "/proc/$_pid/fdinfo/${_f##*/}" 2>/dev/null ;; esac
      done >>"$T316_TMP/stall_$1.txt"
      _cap=1
    fi
    if [ "$_t" -ge 45 ]; then
      kill -TERM "$_pid" 2>/dev/null || true
      sleep 1
      kill -KILL "$_pid" 2>/dev/null || true
      break
    fi
    sleep 1
    _t=$((_t + 1))
  done
  wait "$_pid" 2>/dev/null || true
  wait "$_ap" 2>/dev/null || true
}
echo "T316_CLIENT_START"
gm GPU
if [ "${SW_WSI:-0}" = 1 ] && command -v gnome-text-editor >/dev/null 2>&1; then
  # Verify a real GTK4 app stays alive using GskGLRenderer on PanVK sw-WSI.
  timeout 4 env GTK_A11Y=none NO_AT_BRIDGE=1 GIO_USE_VFS=local GDK_DEBUG=no-portals GTK_USE_PORTAL=0 \
    GSETTINGS_BACKEND=memory MESA_GLES_VERSION_OVERRIDE=3.0 GDK_GL=gles GSK_RENDERER=ngl GSK_DEBUG=renderer \
    gnome-text-editor --standalone >"$T316_TMP/app.log" 2>&1
  arc=$?
  if [ "$arc" = 124 ] && grep -q "Using renderer 'GskGLRenderer'" "$T316_TMP/app.log" && grep -qi 'panvk' "$T316_TMP/app.log"; then
    echo "T316_APP_GPU=1"
  else
    echo "T316_APP_GPU=0"
  fi
fi
echo "T316_SW_START"
unset EGL_PLATFORM LIBGL_KOPPER_DRI2 LIBGL_DRIVERS_PATH; LD_LIBRARY_PATH=/usr/lib/aarch64-linux-gnu LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe MESA_LOADER_DRIVER_OVERRIDE= gm SW
echo "T316_CLIENT_DONE"
exec sleep 100000
EOS
cat > "$OUT/session.sh" <<EOS
#!/bin/sh
echo \$\$ > $GT/phoc.pid
export XDG_RUNTIME_DIR=/run/host-xdg WAYLAND_DISPLAY=lodos-wl-t316
export WLR_BACKENDS=wayland WLR_NO_HARDWARE_CURSORS=1 WLR_RENDERER=$PHOC_RENDERER LODOS_WLR_NODRM=1 WLR_RENDERER_ALLOW_SOFTWARE=1
export LODOS_PRESENT_LOG=1 LODOS_WLR_AHB=$AHB LODOS_AHB_WSI_SOCK=$AHB_SOCKET
export SW_WSI=$SW_WSI GLMARK_BENCH='$GLMARK_BENCH'
export T316_TMP=$GT
export GPU_CLIENT_ENV='${GPU_CLIENT_ENV:-}' GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json EGL_PLATFORM=surfaceless PANVK_KBASE_DMA_HEAP=/dev/dma_heap/$HEAP PANVK_DEBUG=no_crc
unset MESA_VK_WSI_DEBUG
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
  if [ -z "$T_START" ] && grep -q 'T316_CLIENT_START' <<<"$S"; then T_START=$(date +%s); fi
  if [ "$DUMPED" = 0 ] && [ -n "$T_START" ] && [ $(( $(date +%s) - T_START )) -ge 6 ]; then
    "${ADB[@]}" shell "rm -f $RUN/t316.ppm; kill -USR1 $PID_WL"
    for _ in $(seq 50); do "${ADB[@]}" shell "test -s $RUN/t316.ppm" >/dev/null 2>&1 && break; sleep .2; done
    sleep 1; "${ADB[@]}" pull "$RUN/t316.ppm" "$OUT/frame.ppm" >/dev/null && python3 -I scripts/ppm2png.py "$OUT/frame.ppm" "$PNG"
    DUMPED=1
  fi
  grep -q 'T316_CLIENT_DONE' <<<"$S" && break
  kill -0 "$GPID" 2>/dev/null || break
  sleep 1
done
sleep 1
phoc_log > "$OUT/phoc.log" || true
STALL_CAPTURED=0
for t in GPU SW; do
  "${ADB[@]}" pull "$GTH/wl_$t.log" "$OUT/wl_$t.log" >/dev/null 2>&1 || true
  "${ADB[@]}" pull "$GTH/bt_$t.txt" "$OUT/bt_$t.txt" >/dev/null 2>&1 || true
  if "${ADB[@]}" pull "$GTH/stall_$t.txt" "$OUT/stall_$t.txt" >/dev/null 2>&1 && [ -s "$OUT/stall_$t.txt" ]; then
    STALL_CAPTURED=1
  fi
done
"${ADB[@]}" shell "cat $RUN/$SOCKET.log" > "$OUT/wl.log" 2>/dev/null || true
CRASH=0
grep -qiE 'segmentation fault|core dumped|Failed to create server' "$OUT/phoc.log" && CRASH=1
"${ADB[@]}" shell "kill -0 $PID_WL" 2>/dev/null || CRASH=1
grep -q T316_CLIENT_DONE "$OUT/phoc.log" || CRASH=1

# 5. Metrics.
grep -q 'linux-dmabuf v3 global' "$OUT/phoc.log" || echo "note: phoc log has no linux-dmabuf v3 global line" >&2
R=$(sed -n 's/.*T316_GLMARK_GPU .*GL_RENDERER: *//p' "$OUT/phoc.log" | tail -1 | tr -d '\r')
FG=$(sed -n 's/.*T316_GLMARK_GPU.*FPS: \([0-9][0-9.]*\).*/\1/p' "$OUT/phoc.log" | tail -1)
FS=$(sed -n 's/.*T316_GLMARK_SW.*FPS: \([0-9][0-9.]*\).*/\1/p' "$OUT/phoc.log" | tail -1)
NREQ=$(sed -n 's/.*T316_DMABUFREQ_GPU=\([0-9]*\).*/\1/p' "$OUT/phoc.log" | tail -1)
echo "CLIENT_RENDERER=${R:-unknown}"
echo "DMABUF=$([ "${NREQ:-0}" -gt 0 ] && echo 1 || echo 0)"
echo "DMABUF_REQUESTS=${NREQ:-0}"
if [ "${NREQ:-0}" -gt 0 ]; then
  echo "WSI=dmabuf"
elif grep -q 'T316_CLIENT_DONE' "$OUT/phoc.log" && [ "${CRASH:-1}" = 0 ] && [ -n "${R:-}" ]; then
  # Mesa's sw WSI path presents wl_shm buffers and never creates linux-dmabuf params.
  echo "WSI=sw"
else
  echo "WSI=unknown"
fi
echo "FPS_GPU=${FG:-0}"
echo "FPS_SW=${FS:-0}"
AG=$(sed -n 's/.*T316_APP_GPU=\([01]\).*/\1/p' "$OUT/phoc.log" | tail -1)
[ -z "$AG" ] || echo "APP_GPU=$AG"
echo "ZC_COUNT=$(grep -c 'ZERO_COPY_PRESENT slot=' "$OUT/phoc.log" || true)"
echo "CRASH=$CRASH"
echo "STALL_CAPTURED=$STALL_CAPTURED"
echo "screenshot: $PNG (dumped=$DUMPED)"
