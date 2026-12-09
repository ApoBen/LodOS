#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: test phoc GLES2/Zink rendering with patched wlroots (T091)
# Test phoc GLES2/Zink rendering with patched wlroots (T091)
# Usage: bash scripts/pc-phoc-gles.sh [PHOC_RENDERER=gles2|zink|pixman]
# Needs: pc (guest phosh), gpu (host Vulkan ICD for Zink)
# T091: phoc GLES2/Zink rendering through patched wlroots and SHM readback.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); cd "$ROOT"
OUT=$ROOT/build/pc-guest-gpu; RFS=$ROOT/build/pc-rootfs
RUN=/tmp/lodos-run-$(id -u)/lodos-phoc-gles
SOCK=lodos-phoc-gles; W=${PC_DESKTOP_W:-720}; H=${PC_DESKTOP_H:-1600}
VKS=@lodos-vk-t091-$$
PHOC_RENDERER=${LODOS_PHOC_RENDERER:-gles2}
SCREENSHOT=${OUT_PNG:-docs/screens/T089-phoc-gles.png}
HOST_ICD=${HOST_ICD:-/usr/share/vulkan/icd.d/intel_icd.json}
VKH=$ROOT/third_party/src/Vulkan-Headers
mkdir -p "$OUT" "$RUN" "$RFS/opt/lodos-wlr/lib" docs/screens
chmod 700 "$RUN"
# pc-guest binds the host XDG runtime directory at /run/host-xdg. Keep the
# nested compositor socket in that directory so the guest can connect to it.
export XDG_RUNTIME_DIR="$RUN"
[ -x "$RFS/usr/bin/phoc" ] || { echo 'PC guest phoc missing; run scripts/pc-guest.sh setup' >&2; exit 1; }
[ -s "$ROOT/build/wlroots-nodrm/libwlroots-0.18.so" ] || { echo 'patched wlroots library missing; build T090 first' >&2; exit 1; }
[ -f "$HOST_ICD" ] || { echo "host Vulkan ICD missing: $HOST_ICD" >&2; exit 1; }
cp "$ROOT/build/wlroots-nodrm/libwlroots-0.18.so" "$RFS/opt/lodos-wlr/lib/libwlroots-0.18.so"

# Optional in-guest crash capture. OUT is bind-mounted at /tmp/lodos-gpu.
BT_ENV=()
if [ "${PHOC_BT:-}" = 1 ]; then
  "${CC:-gcc}" -shared -fPIC -O2 -Wall -Wextra -o "$OUT/t091-segvbt.so" tools/segv-bt/segvbt.c -ldl
  rm -f "$OUT/t091-bt.txt"
  BT_ENV+=(LD_PRELOAD=/tmp/lodos-gpu/t091-segvbt.so)
fi

# Prepare the same guest Mesa Zink and LodOS Vulkan bridge used by T073.
[ -f "$VKH/registry/vk.xml" ] || { mkdir -p third_party/src; git clone -q --depth 1 --branch v1.4.369 https://github.com/KhronosGroup/Vulkan-Headers "$VKH"; }
if [ ! -f "$OUT/mesa-install/lib/libEGL.so.1" ]; then
  EXTRA_BINDS="-b $ROOT:$ROOT" bash scripts/pc-guest.sh run /bin/sh -c 'export DEBIAN_FRONTEND=noninteractive; apt-get update -qq && apt-get install -y -qq --no-install-recommends git meson ninja-build gcc g++ pkg-config python3-mako python3-yaml python3-ply flex bison libexpat1-dev libzstd-dev zlib1g-dev libdrm-dev libwayland-dev libwayland-egl-backend-dev libelf-dev libx11-dev libxrandr-dev libxext-dev libxxf86vm-dev libxdamage-dev libxfixes-dev libx11-xcb-dev libxcb-keysyms1-dev libxshmfence-dev libxcb-glx0-dev libxcb-shm0-dev libxcb-randr0-dev libxcb-dri2-0-dev libxcb-dri3-dev libxcb-present-dev libxcb-sync-dev libxcb-xfixes0-dev'
  EXTRA_BINDS="-b $ROOT:$ROOT" bash scripts/pc-guest.sh run "$ROOT/scripts/pc-build-mesa-gpu-guest.sh"
fi
GEN=$OUT/gen; mkdir -p "$GEN"
python3 native/vk-bridge/gen/gen.py "$VKH/registry/vk.xml" native/vk-bridge/gen/cmds_icd.txt "$GEN"
CC=${CC:-gcc}; SRC=native/vk-bridge
CF=(-std=c11 -O2 -Wall -Wextra -Werror -I "$VKH/include" -I "$SRC/gen" -I "$GEN" -I "$SRC/client")
"$CC" "${CF[@]}" "$SRC/server/vkb_server.c" "$GEN/vkb_rpc_common.c" "$GEN/vkb_rpc_server.c" "$SRC/transport/ring.c" "$SRC/transport/sock.c" -ldl -lpthread -o "$OUT/vkb_server"
"$CC" "${CF[@]}" -fPIC -shared -Wl,--version-script="$SRC/icd/icd.map" "$SRC/icd/icd.c" "$SRC/client/vkbc.c" "$GEN/vkb_rpc_common.c" "$GEN/vkb_rpc_client.c" "$SRC/transport/ring.c" "$SRC/transport/sock.c" -lpthread -ldl -o "$OUT/libvulkan_lodos.so"
cat >"$OUT/guest_icd.json" <<'EOF'
{"file_format_version":"1.0.0","ICD":{"library_path":"/tmp/lodos-gpu/libvulkan_lodos.so","api_version":"1.3"}}
EOF
cp "$OUT/libvulkan_lodos.so" "$RFS/tmp/libvulkan_lodos.so"
cp "$OUT/guest_icd.json" "$RFS/tmp/lodos_icd.json"
(cd native/lodos-wl && cargo build --release --features headless -q)
WL=$ROOT/native/lodos-wl/target/release/lodos-wl
CTL=$RUN/ctl; WLOG=$OUT/t091-wl.log; GLOG=$OUT/t091-phoc.log; VLOG=$OUT/t091-vkb.log
rm -f "$RUN/$SOCK" "$RUN/$SOCK.lock" "$CTL" "$OUT/t091-frame.ppm"
WL_PID=; VK_PID=; G_PID=
stop_group() {
  local p=$1; [ -n "$p" ] || return 0
  kill -TERM -- -"$p" 2>/dev/null || kill -TERM "$p" 2>/dev/null || true
  for _ in $(seq 40); do kill -0 -- -"$p" 2>/dev/null || break; sleep 0.1; done
  kill -KILL -- -"$p" 2>/dev/null || kill -KILL "$p" 2>/dev/null || true
  wait "$p" 2>/dev/null || true
}
cleanup() {
  set +e
  stop_group "$G_PID"; G_PID=
  stop_group "$WL_PID"; WL_PID=
  stop_group "$VK_PID"; VK_PID=
  rm -f "$RUN/$SOCK" "$RUN/$SOCK.lock" "$CTL"
}
trap cleanup EXIT INT TERM

setsid env VK_DRIVER_FILES="$HOST_ICD" VK_ICD_FILENAMES="$HOST_ICD" LODOS_VK_SOCK="$VKS" "$OUT/vkb_server" >"$VLOG" 2>&1 & VK_PID=$!
for _ in $(seq 1 100); do grep -q listening "$VLOG" && break; sleep 0.05; done
grep -q listening "$VLOG" || { cat "$VLOG"; exit 1; }
setsid env LODOS_WL_WIDTH=$W LODOS_WL_HEIGHT=$H LODOS_WL_NO_DMABUF=1 LODOS_WL_CTL="$CTL" "$WL" "$RUN/$SOCK" >"$WLOG" 2>&1 & WL_PID=$!
for _ in $(seq 1 100); do [ -S "$RUN/$SOCK" ] && break; sleep 0.05; done
[ -S "$RUN/$SOCK" ] || { cat "$WLOG"; exit 1; }
printf '[core]\nxwayland=false\n\n[output:WL-1]\nmode=%dx%d\nscale=1\n' "$W" "$H" >"$RFS/tmp/lodos-t091-phoc.ini"
cat >"$RFS/tmp/lodos-t091-foot.sh" <<'EOF'
#!/bin/sh
printf '\033[1mLodOS T091\033[0m  phoc GLES2 on Zink\n'
printf 'WAYLAND_DISPLAY=%s\n' "$WAYLAND_DISPLAY"
for row in 0 1 2 3 4 5 6 7; do
  for col in 0 1 2 3 4 5 6 7; do printf '\033[48;5;%dm    ' $((row * 32 + col)); done
  printf '\033[0m\n'
done
exec sleep 100000
EOF
chmod 755 "$RFS/tmp/lodos-t091-foot.sh"
# Keep phoc's wlroots and GLib debug output in the captured log. The patched
# wlroots renderer also emits its GL renderer identity at WLR_ERROR severity
# so the verification line survives phoc's GLib filtering.
GPUENV=(WAYLAND_DISPLAY="$SOCK" G_MESSAGES_DEBUG=all WLR_DEBUG=1 WLR_BACKENDS=wayland WLR_RENDERER="$PHOC_RENDERER" WLR_NO_HARDWARE_CURSORS=1 LODOS_WLR_NODRM=1 LODOS_NODRM_TESTCLEAR="${LODOS_NODRM_TESTCLEAR:-0}" LODOS_NODRM_SCENE_PROBE="${LODOS_NODRM_SCENE_PROBE:-0}" MESA_LOADER_DRIVER_OVERRIDE=zink LIBGL_KOPPER_DRI2=1 VK_DRIVER_FILES=/tmp/lodos_icd.json VK_ICD_FILENAMES=/tmp/lodos_icd.json LODOS_VK_SOCK="$VKS" LD_LIBRARY_PATH="/opt/lodos-wlr/lib:/tmp/lodos-gpu/mesa-install/lib:/usr/lib/x86_64-linux-gnu" LIBGL_DRIVERS_PATH=/tmp/lodos-gpu/mesa-install/lib/dri EGL_PLATFORM=wayland)
setsid env EXTRA_BINDS="-b $OUT:/tmp/lodos-gpu" bash scripts/pc-guest.sh run /usr/bin/env "${GPUENV[@]}" "${BT_ENV[@]}" phoc -C /tmp/lodos-t091-phoc.ini -E 'foot /tmp/lodos-t091-foot.sh' >"$GLOG" 2>&1 & G_PID=$!
for _ in $(seq 1 240); do
  if [ "$PHOC_RENDERER" = pixman ]; then
    grep -q 'new xdg_toplevel' "$WLOG" && break
  else
    grep -q 'GL renderer:' "$GLOG" && grep -q 'new xdg_toplevel' "$WLOG" && break
  fi
  kill -0 "$G_PID" 2>/dev/null || { tail -60 "$GLOG"; exit 1; }
  sleep 0.25
done
if [ "$PHOC_RENDERER" = pixman ]; then
  echo 'PHOC_RENDERER=pixman'
else
  grep -q 'GL renderer:' "$GLOG" || { tail -60 "$GLOG"; echo 'missing wlroots GL renderer log' >&2; exit 1; }
  R=$(sed -n 's/.*GL renderer: //p' "$GLOG" | tail -1)
  [ -n "$R" ] || { tail -60 "$GLOG"; echo 'empty wlroots GL renderer string' >&2; exit 1; }
  echo "PHOC_RENDERER=$R"
  case "$R" in
    *zink*|*Zink*) ;;
    *) echo 'phoc wlroots renderer is not Zink' >&2; exit 1 ;;
  esac
fi
grep -q 'new xdg_toplevel' "$WLOG" || { tail -40 "$WLOG"; echo 'phoc produced no nested surface' >&2; exit 1; }
if [ "$PHOC_RENDERER" != pixman ]; then
  # Modeset can produce several valid but blank frames before phoc paints the
  # first scene. Do not capture the nested framebuffer until wlroots has read
  # back actual GLES pixels into an SHM commit.
  READY=0
  for _ in $(seq 1 "${PC_RENDER_WAIT:-100}"); do
    if grep -Eq 'LODOS_NODRM shm commit .*nonblack=[1-9][0-9]*/' "$GLOG"; then
      READY=1
      break
    fi
    kill -0 "$G_PID" 2>/dev/null || { tail -60 "$GLOG"; exit 1; }
    sleep 0.1
  done
  [ "$READY" = 1 ] || { tail -60 "$GLOG"; echo 'GLES SHM readback stayed black' >&2; exit 1; }
fi
sleep "${PC_DESKTOP_WAIT:-5}"
python3 -I tools/wlctl.py "$CTL" dump "$OUT/t091-frame.ppm"
python3 -I scripts/ppm2png.py "$OUT/t091-frame.ppm" "$SCREENSHOT"
echo "phoc screenshot: $SCREENSHOT"
if [ "${PHOC_BT:-}" = 1 ] && [ ! -s "$OUT/t091-bt.txt" ]; then
  printf 'NO_CRASH\n' >"$OUT/t091-bt.txt"
fi
