#!/usr/bin/env bash
# Run guest GL/Vulkan benchmarks in a bounded temporary Plan B phoc session.
# Usage: phone-bench.sh [PANVK_BUILD=path]
# Needs: phone, gpu
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T313: run guest GL/Vulkan benchmarks in a bounded temporary Plan B phoc session.
set -euo pipefail
export LC_ALL=C
source "$(dirname "$0")/phone-guest-lib.sh"

W=1280; H=720
HOST=/data/local/tmp/lodos/phone-phosh
RUN=$HOST/run
RUN_ID="$(date +%s)-$$-$RANDOM"
SOCKET="lodos-bench-$RUN_ID"
GT="/tmp/lodos-bench-$RUN_ID"; GTH=$RFS$GT
RUNTIME="bench-$RUN_ID"
OUT=build/phone-bench
mkdir -p "$OUT"
EXTRA_BINDS="-b $RUN:/run/host-xdg"; export EXTRA_BINDS

BATTERY=$("${ADB[@]}" shell dumpsys battery | sed -n 's/.*level: //p' | head -1 | tr -d '\r')
[[ "$BATTERY" =~ ^[0-9]+$ ]] || { echo "unable to read battery level" >&2; exit 1; }
(( BATTERY >= 20 )) || { echo "battery below 20%; benchmark aborted" >&2; exit 1; }
THERMAL=$("${ADB[@]}" shell dumpsys thermalservice | sed -n 's/.*Thermal Status: *\([^[:space:]]*\).*/\1/p' | head -1 | tr -d '\r')
[[ -n "$THERMAL" ]] || THERMAL=unknown
PREFS=$("${ADB[@]}" shell "run-as org.lodos.app cat shared_prefs/lodos_settings.xml" 2>/dev/null || true)
ZEROCOPY=$(sed -n 's/.*name="zero_copy" value="\([^"]*\)".*/\1/p' <<<"$PREFS" | tr -d '\r' | head -1)
case "$ZEROCOPY" in true) ZEROCOPY=on ;; false|'') ZEROCOPY=off ;; *) echo "unknown zero-copy preference: $ZEROCOPY" >&2; exit 1 ;; esac

# Build/install the same PanVK guest stack used by the T316 phone client.
PANVK_BUILD=${PANVK_BUILD:-build/panvk-kbase-glibc} bash scripts/phone-guest-panvk.sh

# T316's bounded phoc pattern, with the Plan B sw-WSI environment used by LodOS.
bash scripts/phone-wlroots-build.sh
bash scripts/phone-mesa-egl-build.sh
guest 'export DEBIAN_FRONTEND=noninteractive; need=""; for p in glmark2-es2-wayland vkmark vulkan-tools; do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done; [ -z "$need" ] || { apt-get update -q && apt-get install -y -q --no-install-recommends $need; }'

"${ADB[@]}" shell "mkdir -p $HOST/bin $RUN $GTH $RFS/usr/local/lib/lodos && chmod 700 $RUN && mkdir -m 700 $RUN/$RUNTIME"
grep -qa 'dumped PPM' build/rs/arm64/lodos-wl 2>/dev/null || bash scripts/build-rs.sh native/lodos-wl --features headless >/dev/null
[ -s build/u2a/libunix2abstract.so ] || { echo 'build/u2a/libunix2abstract.so missing (T043)' >&2; exit 1; }
if [ native/unix2abstract/unix2abstract.c -nt build/u2a/libunix2abstract.so ]; then
  clang --target=aarch64-linux-gnu -O2 -Wall -fPIC -shared -nostdlib -fno-builtin -fuse-ld=lld -o build/u2a/libunix2abstract.so native/unix2abstract/unix2abstract.c
fi

PID_WL=; GPID=
cleanup() {
  set +e
  [ -z "$PID_WL" ] || "${ADB[@]}" shell "kill $PID_WL" >/dev/null 2>&1
  [ -z "$GPID" ] || guest "kill \$(cat $GT/phoc.pid 2>/dev/null) 2>/dev/null; true" >/dev/null 2>&1
  [ -z "$GPID" ] || { sleep 1; kill "$GPID" 2>/dev/null; wait "$GPID" 2>/dev/null; }
  "${ADB[@]}" shell "rm -f $RUN/$SOCKET $RUN/$SOCKET.lock $RUN/$SOCKET.pid; rm -rf $RUN/$RUNTIME"
}
trap cleanup EXIT INT TERM

"${ADB[@]}" push build/u2a/libunix2abstract.so "$RFS/usr/local/lib/lodos/libunix2abstract.so" >/dev/null
"${ADB[@]}" shell "chmod 755 $RFS/usr/local/lib/lodos/libunix2abstract.so"
"${ADB[@]}" push build/rs/arm64/lodos-wl "$HOST/bin/$SOCKET" >/dev/null
"${ADB[@]}" shell "chmod 755 $HOST/bin/$SOCKET; XKB_CONFIG_ROOT=$RFS/usr/share/X11/xkb LODOS_WL_NO_DMABUF=1 LODOS_WL_WIDTH=$W LODOS_WL_HEIGHT=$H nohup $HOST/bin/$SOCKET $RUN/$SOCKET >$RUN/$SOCKET.log 2>&1 </dev/null & echo \$! >$RUN/$SOCKET.pid"
for _ in $(seq 50); do "${ADB[@]}" shell "grep -q 'listening on abstract @lodos-$SOCKET' $RUN/$SOCKET.log" 2>/dev/null && break; sleep .1; done
PID_WL=$("${ADB[@]}" shell "cat $RUN/$SOCKET.pid" | tr -d '\r')
"${ADB[@]}" shell "kill -0 $PID_WL" || { echo 'lodos-wl did not start' >&2; exit 1; }

printf '[core]\nxwayland=false\n\n[output:WL-1]\nmode=%dx%d\nscale=1\n' "$W" "$H" > "$OUT/phoc.ini"
"${ADB[@]}" push "$OUT/phoc.ini" "$GTH/phoc.ini" >/dev/null
cat > "$OUT/client.sh" <<'EOS'
#!/bin/sh
export GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json
export EGL_PLATFORM=wayland LIBGL_KOPPER_DRI2=1
export LD_LIBRARY_PATH=/opt/mesa-lodos/lib:/usr/lib/aarch64-linux-gnu LIBGL_DRIVERS_PATH=/opt/mesa-lodos/lib
export MESA_VK_WSI_DEBUG=sw PANVK_DEBUG=no_crc
echo BENCH_CLIENT_START
for n in 1 2 3; do
  gl=$(timeout 180 glmark2-es2-wayland --fullscreen -s 1280x720 -b build -b texture -b shading 2>&1) || { echo "GLMARK_FAIL_$n"; printf '%s\n' "$gl"; exit 31; }
  echo "$gl" | sed -n 's/.*GL_RENDERER[ :=][ :=]*//p' | head -1 | sed 's/^/BENCH_RENDERER=/'
  gs=$(printf '%s\n' "$gl" | sed -n 's/.*glmark2 Score: *\([0-9][0-9]*\).*/\1/p' | tail -1)
  [ -n "$gs" ] || { echo "GLMARK_SCORE_MISSING_$n"; exit 32; }
  echo "BENCH_GL_$n=$gs"
  vk=$(timeout 180 vkmark --winsys wayland --size 1280x720 2>&1) || { echo "VKMARK_FAIL_$n"; printf '%s\n' "$vk"; exit 33; }
  vs=$(printf '%s\n' "$vk" | sed -nE 's/.*Score: *([0-9]+).*/\1/p' | tail -1)
  [ -n "$vs" ] || { echo "VKMARK_SCORE_MISSING_$n"; exit 34; }
  echo "BENCH_VK_$n=$vs"
done
echo BENCH_CLIENT_DONE
exec sleep 100000
EOS
cat > "$OUT/session.sh" <<EOS
#!/bin/sh
echo \$\$ > $GT/phoc.pid
export XDG_RUNTIME_DIR=/run/host-xdg/$RUNTIME WAYLAND_DISPLAY=/run/host-xdg/$SOCKET LODOS_U2A_PREFIX=/run/host-xdg
export LD_PRELOAD=/usr/local/lib/lodos/libunix2abstract.so
export WLR_BACKENDS=wayland WLR_NO_HARDWARE_CURSORS=1 WLR_RENDERER=pixman LODOS_WLR_NODRM=1 LODOS_WLR_AHB=0
export WLR_RENDERER_ALLOW_SOFTWARE=1 LODOS_AHB_WSI_SOCK=/run/host-xdg/ahb-bench.sock
export GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json
export EGL_PLATFORM=surfaceless LD_LIBRARY_PATH=/opt/wlr-lodos/lib:/usr/lib/aarch64-linux-gnu MESA_VK_WSI_DEBUG=sw G_MESSAGES_DEBUG=all WLR_DEBUG=1
export PANVK_KBASE_DMA_HEAP=/dev/dma_heap/mtk_mm PANVK_DEBUG=no_crc
exec phoc -C $GT/phoc.ini -E $GT/client.sh
EOS
"${ADB[@]}" push "$OUT/client.sh" "$GTH/client.sh" >/dev/null
"${ADB[@]}" push "$OUT/session.sh" "$GTH/session.sh" >/dev/null
"${ADB[@]}" shell "chmod 755 $GTH/client.sh $GTH/session.sh; rm -f $GTH/phoc.log"
guest "cd /tmp && exec $GT/session.sh >$GT/phoc.log 2>&1" &
GPID=$!

phoc_log() { "${ADB[@]}" shell "cat $GTH/phoc.log 2>/dev/null" | tr -d '\r'; }
DONE=0
for _ in $(seq 3600); do
  S=$(phoc_log || true)
  if grep -q BENCH_CLIENT_DONE <<<"$S"; then DONE=1; break; fi
  if grep -qE 'GLMARK_FAIL|VKMARK_FAIL|SCORE_MISSING' <<<"$S"; then printf '%s\n' "$S" >&2; exit 1; fi
  kill -0 "$GPID" 2>/dev/null || break
  sleep 1
done
(( DONE == 1 )) || { phoc_log >&2; echo 'benchmark session did not finish' >&2; exit 1; }
phoc_log > "$OUT/session.log"
GL1=$(sed -n 's/^BENCH_GL_1=//p' "$OUT/session.log"); GL2=$(sed -n 's/^BENCH_GL_2=//p' "$OUT/session.log"); GL3=$(sed -n 's/^BENCH_GL_3=//p' "$OUT/session.log")
VK1=$(sed -n 's/^BENCH_VK_1=//p' "$OUT/session.log"); VK2=$(sed -n 's/^BENCH_VK_2=//p' "$OUT/session.log"); VK3=$(sed -n 's/^BENCH_VK_3=//p' "$OUT/session.log")
RENDERER=$(sed -n 's/^BENCH_RENDERER=//p' "$OUT/session.log" | head -1)
VKDEV=$(guest 'VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json vulkaninfo --summary 2>/dev/null' | sed -n 's/.*deviceName *= *//p' | head -1 | sed 's/[[:space:]]*$//')
[[ -n "$GL1$GL2$GL3$VK1$VK2$VK3$RENDERER$VKDEV" ]] || { echo 'benchmark metrics missing' >&2; exit 1; }
median() { printf '%s\n' "$@" | sort -n | sed -n '2p'; }
printf 'GLMARK2=%s\n' "$(median "$GL1" "$GL2" "$GL3")"
printf 'VKMARK=%s\n' "$(median "$VK1" "$VK2" "$VK3")"
printf 'RENDERER=%s\n' "$RENDERER"
printf 'VKDEV=%s\n' "$VKDEV"
printf 'ZEROCOPY=%s\n' "$ZEROCOPY"
printf 'BATT=%s\n' "$BATTERY"
printf 'THERMAL=%s\n' "$THERMAL"
