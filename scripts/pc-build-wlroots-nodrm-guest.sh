#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: test patched wlroots inside PC guest for phoc GLES2/Zink (T090)
# Build patched wlroots inside PC guest for phoc GLES2/Zink (T090)
# Usage: Invoked inside pc-guest.sh run with $ROOT bind-mounted
# Needs: pc (guest build tools), gpu (host Vulkan for Zink)
# Build patched wlroots inside the Debian PC guest with phoc-compatible features.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC=$ROOT/build/wlroots-src
WORK=$ROOT/build/wlroots-nodrm-src
BUILD=$ROOT/build/wlroots-nodrm
PATCH=$ROOT/patches/wlroots/0001-lodos-nodrm-gles2-shm-readback.patch
AHB_PATCH=$ROOT/patches/wlroots/0003-lodos-ahb-zero-copy-present.patch

[ -d "$SRC" ] || { echo "wlroots source missing: $SRC" >&2; exit 1; }
[ -s "$PATCH" ] || { echo "wlroots patch missing: $PATCH" >&2; exit 1; }

# Keep the source pristine so each run applies the patch exactly once.
rm -rf "$WORK" "$BUILD"
cp -a "$SRC" "$WORK"
patch -d "$WORK" -p1 < "$PATCH"
patch -d "$WORK" -p1 < "$AHB_PATCH"   # T273: LODOS_WLR_AHB=1 present path (needs the injected allocator below)
# D34: inject lodos_ahb allocator into the work copy (after patch; never the pristine SRC).
bash "$ROOT/scripts/wlr-ahb-inject.sh" "$WORK"

EXTRA_BINDS="-b $ROOT:$ROOT" bash "$ROOT/scripts/pc-guest.sh" run /bin/sh -ec '
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq --no-install-recommends \
    build-essential git meson ninja-build pkg-config wayland-protocols \
    libwayland-dev libdrm-dev libinput-dev libudev-dev libseat-dev \
    libxkbcommon-dev libpixman-1-dev libegl-dev libgles-dev libgbm-dev \
    libvulkan-dev glslang-tools hwdata libdisplay-info-dev libliftoff-dev \
    xwayland libxcb1-dev libxcb-errors-dev libxcb-ewmh-dev libxcb-icccm4-dev libxcb-res0-dev \
    libxcb-composite0-dev libxcb-render0-dev libxcb-xinput-dev \
    libxcb-shape0-dev libxcb-xfixes0-dev libxcb-xkb-dev libxcb-randr0-dev \
    libxcb-present-dev libxcb-sync-dev libxcb-dri3-dev libxcb-shm0-dev \
    libxcb-render-util0-dev libxcb-cursor-dev
  meson setup "$1" "$2" \
    --prefix=/opt/lodos-wlr \
    -Dbackends=drm,libinput \
    -Dxwayland=enabled \
    -Drenderers=gles2,vulkan \
    -Dexamples=false \
    -Dc_link_args=-Wl,-rpath,\$ORIGIN/rt-libs
  ninja -C "$2"
' sh "$WORK" "$BUILD"

# The guest build path is host-visible through the bind mount. Preserve the
# exact SONAME expected by phoc and keep Meson introspection beside the library.
LIB=$(find "$BUILD" -maxdepth 1 -type f -name 'libwlroots-0.18.so*' -print -quit)
[ -n "$LIB" ] || { echo 'wlroots build produced no libwlroots-0.18.so' >&2; exit 1; }
if [ "$LIB" != "$BUILD/libwlroots-0.18.so" ]; then
  cp -L "$LIB" "$BUILD/libwlroots-0.18.so"
fi
grep -a -q 'LODOS_WLR_NODRM' "$BUILD/libwlroots-0.18.so" || {
  echo 'built wlroots library does not contain the LodOS patch' >&2; exit 1;
}
# Runtime loader: RUNPATH $ORIGIN/rt-libs (set via c_link_args above) finds only
# these two Debian libs. Do NOT link the whole pc-rootfs lib dir: it pulls Debian
# libEGL/libgbm and breaks EGL (T268 a2).
mkdir -p "$BUILD/rt-libs"
for f in libdisplay-info.so.2 libliftoff.so.0; do
  ln -sfn "../../pc-rootfs/usr/lib/x86_64-linux-gnu/$f" "$BUILD/rt-libs/$f"
done
echo "built $BUILD/libwlroots-0.18.so"
