#!/usr/bin/env bash
# T091: phoc GLES2/Zink rendering through patched wlroots and SHM readback.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); cd "$ROOT"
OUT=$ROOT/build/pc-guest-gpu; RFS=$ROOT/build/pc-rootfs
RUN=/tmp/lodos-run-$(id -u)/lodos-phoc-gles
SOCK=lodos-phoc-gles; W=${PC_DESKTOP_W:-720}; H=${PC_DESKTOP_H:-1600}
VKS=@lodos-vk-t091-$$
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
cat >"$OUT/phoc-wlroots-abi.c" <<'EOF'
/* Debian phoc references this helper even in a no-DRM wlroots build. */
#include <stdbool.h>

bool wlr_output_is_drm(void *output) {
  (void)output;
  return false;
}

int wlr_drm_connector_get_panel_orientation(void *output) {
  (void)output;
  return 0; /* WL_OUTPUT_TRANSFORM_NORMAL */
}

/* The Debian phoc binary retains an Xwayland cursor reference even though
 * this headless nested session disables Xwayland. */
#include <stdint.h>
void wlr_xwayland_set_cursor(void *xwayland, uint8_t *pixels, uint32_t stride,
    uint32_t width, uint32_t height, int32_t hotspot_x, int32_t hotspot_y) {
  (void)xwayland;
  (void)pixels;
  (void)stride;
  (void)width;
  (void)height;
  (void)hotspot_x;
  (void)hotspot_y;
}
EOF
EXTRA_BINDS="-b $OUT:/tmp/lodos-gpu" bash scripts/pc-guest.sh run gcc -shared -fPIC /tmp/lodos-gpu/phoc-wlroots-abi.c -o /tmp/lodos-gpu/libphoc-wlroots-abi.so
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
GPUENV=(WAYLAND_DISPLAY="$SOCK" WLR_BACKENDS=wayland WLR_RENDERER=gles2 WLR_NO_HARDWARE_CURSORS=1 LODOS_WLR_NODRM=1 MESA_LOADER_DRIVER_OVERRIDE=zink LIBGL_KOPPER_DRI2=1 VK_DRIVER_FILES=/tmp/lodos_icd.json VK_ICD_FILENAMES=/tmp/lodos_icd.json LODOS_VK_SOCK="$VKS" LD_PRELOAD=/tmp/lodos-gpu/libphoc-wlroots-abi.so LD_LIBRARY_PATH="/opt/lodos-wlr/lib:/tmp/lodos-gpu/mesa-install/lib:/usr/lib/x86_64-linux-gnu" LIBGL_DRIVERS_PATH=/tmp/lodos-gpu/mesa-install/lib/dri EGL_PLATFORM=wayland)
setsid env EXTRA_BINDS="-b $OUT:/tmp/lodos-gpu" bash scripts/pc-guest.sh run /usr/bin/env "${GPUENV[@]}" phoc -C /tmp/lodos-t091-phoc.ini -E 'foot /tmp/lodos-t091-foot.sh' >"$GLOG" 2>&1 & G_PID=$!
for _ in $(seq 1 240); do
  grep -q 'GL renderer:' "$GLOG" && grep -q 'new xdg_toplevel' "$WLOG" && break
  kill -0 "$G_PID" 2>/dev/null || { tail -60 "$GLOG"; exit 1; }
  sleep 0.25
done
grep -q 'GL renderer:' "$GLOG" || { tail -60 "$GLOG"; echo 'missing wlroots GL renderer log' >&2; exit 1; }
R=$(sed -n 's/.*GL renderer: //p' "$GLOG" | tail -1)
echo "PHOC_RENDERER=$R"
grep -q 'new xdg_toplevel' "$WLOG" || { tail -40 "$WLOG"; echo 'phoc produced no nested surface' >&2; exit 1; }
sleep "${PC_DESKTOP_WAIT:-5}"
python3 -I tools/wlctl.py "$CTL" dump "$OUT/t091-frame.ppm"
python3 -I scripts/ppm2png.py "$OUT/t091-frame.ppm" docs/screens/T089-phoc-gles.png
echo 'phoc GLES screenshot: docs/screens/T089-phoc-gles.png'
