#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T316: Mesa 26.2.5 EGL + Zink (patches/mesa/0001 LIBGL_KOPPER_DRI2: Wayland zink/kopper without a DRM render node)
# built natively in the PHONE guest into /opt/mesa-lodos. Debian's 25.0.7 EGL falls back to swrast/wl_shm without a
# render node, so GPU clients never reach linux-dmabuf. Idempotent via /opt/mesa-lodos/PATCH_SHA. Uses ANDROID_SERIAL only.
set -euo pipefail
source "$(dirname "$0")/phone-guest-lib.sh"
SRC=$ROOT/third_party/src/mesa-kopper
COMMIT=ddaf85e353442d9d7f192fdcf1823e652e3f2ee3
PATCH=$ROOT/patches/mesa/0001-egl-wayland-zink-kopper-without-render-node.patch
PREFIX=/opt/mesa-lodos
[ -d "$SRC/.git" ] && [ -s "$PATCH" ] || { echo "mesa source/patch missing" >&2; exit 1; }
[ "$(git -C "$SRC" rev-parse HEAD)" = "$COMMIT" ] || { echo "mesa source commit mismatch" >&2; exit 1; }
SHA=$( (cat "$PATCH" "$0"; echo "$COMMIT") | sha256sum | cut -c1-64)
have=$(guest "cat $PREFIX/PATCH_SHA 2>/dev/null; ls $PREFIX/lib/libEGL.so.1 $PREFIX/lib/*/libEGL.so.1 2>/dev/null | head -1" | tr -d '\r' || true)
if grep -q "^$SHA\$" <<<"$have" && grep -q 'libEGL' <<<"$have"; then echo "T316: mesa-lodos up to date"; exit 0; fi
TMPD=$(mktemp -d); trap 'rm -rf "$TMPD"' EXIT
# pristine tag tree (the working tree may already carry the patch); the patch is applied in the guest
git -C "$SRC" archive --format=tar.gz --prefix=mesa/ -o "$TMPD/mesa.tar.gz" "$COMMIT"
cp "$PATCH" "$TMPD/mesa.patch"
cat > "$TMPD/build.sh" <<'GUEST'
#!/bin/sh
set -eu
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q --no-install-recommends build-essential meson ninja-build pkg-config python3-mako python3-yaml \
  python3-packaging bison flex glslang-tools libwayland-dev wayland-protocols libdrm-dev libexpat1-dev libzstd-dev \
  zlib1g-dev libvulkan-dev libx11-dev libxcb1-dev libxext-dev libxfixes-dev libxcb-glx0-dev libxcb-shm0-dev \
  libxcb-dri2-0-dev libxcb-dri3-dev libxcb-present-dev libxcb-sync-dev libxcb-xfixes0-dev libxcb-randr0-dev \
  libxshmfence-dev libxxf86vm-dev libxrandr-dev libwayland-egl-backend-dev libelf-dev libudev-dev patch
rm -rf /tmp/mesa-src /tmp/mesa-build
mkdir /tmp/mesa-src && tar -xzf /tmp/mesa.tar.gz -C /tmp/mesa-src
patch -d /tmp/mesa-src/mesa -p1 < /tmp/mesa.patch
meson setup /tmp/mesa-build /tmp/mesa-src/mesa --prefix=/opt/mesa-lodos --libdir=lib --buildtype=release \
  -Dplatforms=wayland -Dgallium-drivers=zink -Dvulkan-drivers= -Dopengl=true -Degl=enabled -Dglx=disabled \
  -Dgles1=disabled -Dgles2=enabled -Dgbm=disabled -Dllvm=disabled -Dshared-glapi=enabled -Dgallium-va=disabled \
  -Dvideo-codecs= -Dvulkan-layers= -Dvalgrind=disabled -Dlmsensors=disabled -Dlibunwind=disabled \
  -Dspirv-tools=disabled -Dexpat=enabled -Dzstd=enabled
ninja -C /tmp/mesa-build -j7
rm -rf /opt/mesa-lodos
ninja -C /tmp/mesa-build install
echo T316_MESA_BUILD_OK
GUEST
"${ADB[@]}" push "$TMPD/mesa.tar.gz" "$RFS/tmp/mesa.tar.gz" >/dev/null
"${ADB[@]}" push "$TMPD/mesa.patch" "$RFS/tmp/mesa.patch" >/dev/null
"${ADB[@]}" push "$TMPD/build.sh" "$RFS/tmp/lodos-mesa-build.sh" >/dev/null
mkdir -p build/t316
guest "sh /tmp/lodos-mesa-build.sh" 2>&1 | tr -d '\r' | tee build/t316/mesa-build.log | tail -5
grep -q T316_MESA_BUILD_OK build/t316/mesa-build.log || { echo "mesa build failed, see build/t316/mesa-build.log" >&2; exit 1; }
guest "echo $SHA > $PREFIX/PATCH_SHA" >/dev/null
