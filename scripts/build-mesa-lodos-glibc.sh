#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Cross build Mesa 26.2.5 EGL + GLES + Zink with patches/mesa/0001 (Wayland Zink without a DRM render node) for the
# aarch64 Debian guest on a PC. The APK bundles the result (assets/mesa-lodos); without it GTK windows stay empty on
# PanVK, because Debian's Mesa 25.0 falls back to software EGL when there is no render node.
# Usage: scripts/build-mesa-lodos-glibc.sh   Output: build/mesa-lodos/aarch64/*.so* (soname file names, no links)
# Needs: pc (proot rootfs, net, cross gcc)
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
source "$ROOT/orch/env.sh"
SRC_REPO=$ROOT/third_party/src/mesa-kopper
COMMIT=ddaf85e353442d9d7f192fdcf1823e652e3f2ee3
RFS=$ROOT/build/pc-rootfs PROOT=$ROOT/build/proot/x86_64/proot STATE=$ROOT/build/pc-mesa-lodos-glibc OUT=$ROOT/build/mesa-lodos/aarch64
[[ -e $SRC_REPO/.git ]] || git clone -q --depth 1 --branch mesa-26.2.5 https://gitlab.freedesktop.org/mesa/mesa.git "$SRC_REPO"
git -C "$SRC_REPO" cat-file -e "$COMMIT^{commit}" || { echo "mesa source lacks $COMMIT" >&2; exit 1; }
[[ -x $RFS/bin/sh ]] || { echo "PC rootfs missing; run scripts/pc-guest.sh setup first" >&2; exit 1; }
[[ -x $PROOT ]] || bash "$ROOT/scripts/build-proot-pc.sh"
rm -rf "$STATE/src" "$STATE/build" "$STATE/install"; mkdir -p "$STATE"/{src,tmp,shm} "$OUT"; chmod 1777 "$STATE/shm"
git -C "$SRC_REPO" archive --prefix=mesa/ "$COMMIT" | tar -x -C "$STATE/src"
patch -s -d "$STATE/src/mesa" -p1 < "$ROOT/patches/mesa/0001-egl-wayland-zink-kopper-without-render-node.patch"
PROOT_TMP_DIR="$STATE/tmp" "$PROOT" -0 -r "$RFS" --link2symlink --sysvipc \
  -b /dev -b /proc -b /sys -b "$STATE/shm:/dev/shm" -b "$ROOT:$ROOT" -w /root \
  /usr/bin/env ROOT="$ROOT" STATE="$STATE" DEBIAN_FRONTEND=noninteractive /bin/bash -ec '
    dpkg --add-architecture arm64
    apt-get update -q
    apt-get install -y -q --no-install-recommends \
      crossbuild-essential-arm64 pkg-config meson ninja-build python3-mako python3-yaml python3-packaging bison flex \
      glslang-tools wayland-protocols libwayland-bin libwayland-dev:arm64 libwayland-egl-backend-dev:arm64 libdrm-dev:arm64 \
      libexpat1-dev:arm64 libzstd-dev:arm64 zlib1g-dev:arm64 libvulkan-dev:arm64 libudev-dev:arm64
    apt-get clean
    export PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig PKG_CONFIG_SYSROOT_DIR=/
    meson setup "$STATE/build" "$STATE/src/mesa" --cross-file "$ROOT/scripts/cross/aarch64-linux-gnu.ini" \
      --prefix=/opt/mesa-lodos --libdir=lib --buildtype=release \
      -Dplatforms=wayland -Dgallium-drivers=zink -Dvulkan-drivers= -Dopengl=true -Degl=enabled -Dglx=disabled \
      -Dglvnd=disabled -Dgles1=disabled -Dgles2=enabled -Dgbm=disabled -Dllvm=disabled -Dgallium-va=disabled \
      -Dvideo-codecs= -Dvulkan-layers= -Dvalgrind=disabled -Dlmsensors=disabled -Dlibunwind=disabled \
      -Dspirv-tools=disabled -Dexpat=enabled -Dzstd=enabled
    ninja -C "$STATE/build"
    DESTDIR="$STATE/install" ninja -C "$STATE/build" install >/dev/null
  '
rm -f "$OUT"/*
for l in "$STATE"/install/opt/mesa-lodos/lib/*.so*; do
  [[ -L $l ]] && continue
  so=$(readelf -d "$l" | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p'); cp "$l" "$OUT/${so:-$(basename "$l")}"
done
for l in "$OUT"/*; do "$ANDROID_NDK"/toolchains/llvm/prebuilt/*/bin/llvm-strip --strip-unneeded "$l"; done
[[ -s $OUT/libEGL.so.1 && -s $OUT/libGLESv2.so.2 ]] || { echo "libEGL/libGLESv2 not produced" >&2; exit 1; }
strings "$OUT"/* | grep -c LIBGL_KOPPER_DRI2 | grep -qv '^0$' || { echo "patch not in the build" >&2; exit 1; }
ls -la "$OUT"; echo "MESA_LODOS_BUILD_OK"
