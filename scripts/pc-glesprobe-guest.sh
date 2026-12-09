#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: test GLES upload via guest Zink and host ICD through bridge (T139)
# Probe GLES upload via guest Zink and host ICD through bridge (T139)
# Usage: Run as part of T139 probe script, prints test results
# Needs: pc (guest Zink), gpu (host ICD)
# T139: run the GLES upload probe through guest Zink and the LodOS Vulkan bridge.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); cd "$ROOT"
OUT=$ROOT/build/pc-guest-gpu; RFS=$ROOT/build/pc-rootfs
HOST_ICD=${HOST_ICD:-/usr/share/vulkan/icd.d/intel_icd.json}
VKH=$ROOT/third_party/src/Vulkan-Headers
SRC=native/vk-bridge
VKS=@lodos-vk-t139-$$
mkdir -p "$OUT"
[ -x "$RFS/bin/sh" ] || { echo 'PC guest missing; run scripts/pc-guest.sh setup' >&2; exit 1; }
[ -f "$HOST_ICD" ] || { echo "host Vulkan ICD missing: $HOST_ICD" >&2; exit 1; }
[ -f "$VKH/registry/vk.xml" ] || { mkdir -p third_party/src; git clone -q --depth 1 --branch v1.4.369 https://github.com/KhronosGroup/Vulkan-Headers "$VKH"; }

if [ ! -f "$OUT/mesa-install/lib/libEGL.so.1" ]; then
  EXTRA_BINDS="-b $ROOT:$ROOT" bash scripts/pc-guest.sh run /bin/sh -c 'export DEBIAN_FRONTEND=noninteractive; apt-get update -qq && apt-get install -y -qq --no-install-recommends git meson ninja-build gcc g++ pkg-config python3-mako python3-yaml python3-ply flex bison libexpat1-dev libzstd-dev zlib1g-dev libdrm-dev libwayland-dev libwayland-egl-backend-dev libelf-dev libx11-dev libxrandr-dev libxext-dev libxxf86vm-dev libxdamage-dev libxfixes-dev libx11-xcb-dev libxcb-keysyms1-dev libxshmfence-dev libxcb-glx0-dev libxcb-shm0-dev libxcb-randr0-dev libxcb-dri2-0-dev libxcb-dri3-dev libxcb-present-dev libxcb-sync-dev libxcb-xfixes0-dev'
  EXTRA_BINDS="-b $ROOT:$ROOT" bash scripts/pc-guest.sh run "$ROOT/scripts/pc-build-mesa-gpu-guest.sh"
fi

EXTRA_BINDS="-b $ROOT:$ROOT" bash scripts/pc-guest.sh run /bin/sh -c '
set -e
if [ ! -f /usr/include/EGL/egl.h ] || [ ! -f /usr/include/GLES2/gl2.h ]; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq --no-install-recommends gcc libegl-dev libgles-dev
fi
'

GEN=$OUT/gen; mkdir -p "$GEN"
python3 native/vk-bridge/gen/gen.py "$VKH/registry/vk.xml" "$SRC/gen/cmds_icd.txt" "$GEN"
CC=${CC:-gcc}; CF=(-std=c11 -O2 -Wall -Wextra -Werror -I "$VKH/include" -I "$SRC/gen" -I "$GEN" -I "$SRC/client")
"$CC" "${CF[@]}" "$SRC/server/vkb_server.c" "$GEN/vkb_rpc_common.c" "$GEN/vkb_rpc_server.c" "$SRC/transport/ring.c" "$SRC/transport/sock.c" -ldl -lpthread -o "$OUT/vkb_server"
"$CC" "${CF[@]}" -fPIC -shared -Wl,--version-script="$SRC/icd/icd.map" "$SRC/icd/icd.c" "$SRC/client/vkbc.c" "$GEN/vkb_rpc_common.c" "$GEN/vkb_rpc_client.c" "$SRC/transport/ring.c" "$SRC/transport/sock.c" -lpthread -ldl -o "$OUT/libvulkan_lodos.so"
cat >"$OUT/guest_icd.json" <<'EOF'
{"file_format_version":"1.0.0","ICD":{"library_path":"/tmp/lodos-gpu/libvulkan_lodos.so","api_version":"1.3"}}
EOF
cp "$OUT/guest_icd.json" "$RFS/tmp/lodos_icd.json"

VK_PID=
cleanup() {
  local rc=$?
  trap - EXIT INT TERM
  if [ -n "$VK_PID" ]; then
    kill -TERM "$VK_PID" 2>/dev/null || true
    wait "$VK_PID" 2>/dev/null || true
  fi
  exit "$rc"
}
trap cleanup EXIT INT TERM
VKB_TRACE="${VKB_TRACE:-}" VK_DRIVER_FILES="$HOST_ICD" VK_ICD_FILENAMES="$HOST_ICD" LODOS_VK_SOCK="$VKS" "$OUT/vkb_server" >"$OUT/t139-vkb.log" 2>&1 & VK_PID=$!
for _ in $(seq 1 100); do grep -q listening "$OUT/t139-vkb.log" && break; sleep 0.05; done
grep -q listening "$OUT/t139-vkb.log" || { cat "$OUT/t139-vkb.log"; exit 1; }

RESULT=$(EXTRA_BINDS="-b $ROOT:$ROOT -b $OUT:/tmp/lodos-gpu" bash scripts/pc-guest.sh run /usr/bin/env LODOS_VK_SOCK="$VKS" VKB_ICD_TRACE="${VKB_ICD_TRACE:-}" /bin/bash -o pipefail -c '
set -e
cd /mnt/SSD/LodOS
gcc -O2 -Wall -Wextra -o /tmp/lodos-gpu/glesprobe-guest tools/glesprobe/glesprobe.c -lEGL -lGLESv2
run_probe() {
  /usr/bin/env EGL_PLATFORM=surfaceless MESA_LOADER_DRIVER_OVERRIDE=zink \
    VK_ICD_FILENAMES=/tmp/lodos_icd.json LODOS_VK_SOCK="$LODOS_VK_SOCK" VKB_ICD_TRACE="$VKB_ICD_TRACE" \
    LD_LIBRARY_PATH="/tmp/lodos-gpu/mesa-install/lib:/usr/lib/x86_64-linux-gnu" \
    LIBGL_DRIVERS_PATH=/tmp/lodos-gpu/mesa-install/lib/dri "$@" \
    /tmp/lodos-gpu/glesprobe-guest
}
run_probe | sed "s/^/BATCH /"
run_probe VKB_NO_BATCH=1 | sed "s/^/NOBATCH /"
')
echo "$RESULT"

DOC=docs/research/T097-zink-texture.md
if ! grep -q '^## Via bridge (T139)' "$DOC"; then
{
  BATCH_CASES=$(printf '%s\n' "$RESULT" | sed -n '/^BATCH CASE /s/^BATCH //p')
  NOBATCH_CASES=$(printf '%s\n' "$RESULT" | sed -n '/^NOBATCH CASE /s/^NOBATCH //p')
  BATCH_DIFF=0
  diff -u <(printf '%s\n' "$BATCH_CASES") <(printf '%s\n' "$NOBATCH_CASES") >/dev/null || BATCH_DIFF=1
  BLACK_UPLOAD=0
  printf '%s\n' "$RESULT" | grep -Eq '^(BATCH|NOBATCH) CASE (rgba_linear|bgra_linear|bgra_rowlength|bgra_subimage|rgbx_shader) center=0,0,0,' && BLACK_UPLOAD=1 || true
  printf '\n## Via bridge (T139)\n\nRaw probe output from the guest Zink client through libvulkan_lodos.so and the host Arc ICD:\n\n```text\n'
  printf '%s\n' "$RESULT" | grep -E '^(BATCH|NOBATCH) CASE '
  printf '```\n\n'
  if [ "$BATCH_DIFF" = 1 ] && [ "$BLACK_UPLOAD" = 1 ]; then
    printf 'Verdict: batch mode changes probe results, and at least one native-red upload case is black in one mode; both batching and the bridged upload path affect the failure.\n'
  elif [ "$BATCH_DIFF" = 1 ]; then
    printf 'Verdict: batch mode changes at least one probe result, but the native-red upload cases remain nonblack; batching changes behavior without reproducing the black-upload finding.\n'
  elif [ "$BLACK_UPLOAD" = 1 ]; then
    printf 'Verdict: at least one native-red upload case is black in both bridge modes, while BATCH and NOBATCH results match; the black result is in bridge upload handling, independent of batching.\n'
  else
    printf 'Verdict: all native-red upload cases remain nonblack through the bridge and BATCH/NOBATCH results match, so neither bridge upload handling nor command batching reproduces the native Arc black-upload finding.\n'
  fi
} >>"$DOC"

fi
