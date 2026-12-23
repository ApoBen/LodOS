#!/usr/bin/env bash
# Cross build patched wlroots 0.18.2 (patches/wlroots 0001-0009 + lodos_ahb) for the aarch64 Debian guest on a PC.
# Same source/options as scripts/phone-wlroots-build.sh, but in the PC trixie rootfs (multiarch arm64) so the
# APK can bundle the lib (assets/wlr-lodos/) instead of it living only on a dev phone.
# Usage: scripts/build-wlroots-glibc.sh   Output: build/wlr-lodos/aarch64/libwlroots-0.18.so
# Needs: pc (proot rootfs, net, cross gcc)
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
WLR_REPO=$ROOT/build/wlroots-src
WLR_REF=cda69b696d65a53d5d5e75dfed059a3803e0d700
RFS="$ROOT/build/pc-rootfs"
PROOT="$ROOT/build/proot/x86_64/proot"
STATE="$ROOT/build/pc-wlroots-glibc"
SRC="$STATE/src"
OUT="$ROOT/build/wlr-lodos/aarch64"

[ -d "$WLR_REPO/.git" ] || { echo "wlroots source missing: $WLR_REPO" >&2; exit 1; }
[ -x "$RFS/bin/sh" ] || { echo "PC rootfs missing; run scripts/pc-guest.sh setup first" >&2; exit 1; }
[ -x "$PROOT" ] || bash "$ROOT/scripts/build-proot-pc.sh"

rm -rf "$SRC" "$STATE/build"; mkdir -p "$SRC" "$STATE/tmp" "$STATE/shm" "$OUT"; chmod 1777 "$STATE/shm"
git -C "$WLR_REPO" archive --format=tar --prefix=wlroots/ "$WLR_REF" | tar -x -C "$SRC"
bash "$ROOT/scripts/wlr-ahb-inject.sh" "$SRC/wlroots"
for p in "$ROOT"/patches/wlroots/000[1-9]-*.patch; do patch -s -d "$SRC/wlroots" -p1 < "$p"; done

PROOT_TMP_DIR="$STATE/tmp" "$PROOT" -0 -r "$RFS" --link2symlink --sysvipc \
    -b /dev -b /proc -b /sys -b "$STATE/shm:/dev/shm" -b "$ROOT:$ROOT" -w /root \
    /usr/bin/env ROOT="$ROOT" STATE="$STATE" DEBIAN_FRONTEND=noninteractive /bin/bash -ec '
        dpkg --add-architecture arm64
        apt-get update -q
        apt-get install -y -q --no-install-recommends \
          crossbuild-essential-arm64 pkg-config meson ninja-build wayland-protocols libwayland-bin hwdata glslang-tools \
          libwayland-dev:arm64 libdrm-dev:arm64 libinput-dev:arm64 libudev-dev:arm64 libseat-dev:arm64 \
          libxkbcommon-dev:arm64 libpixman-1-dev:arm64 libegl-dev:arm64 libgles-dev:arm64 libgbm-dev:arm64 \
          libvulkan-dev:arm64 libdisplay-info-dev:arm64 libliftoff-dev:arm64 \
          libxcb1-dev:arm64 libxcb-errors-dev:arm64 libxcb-ewmh-dev:arm64 libxcb-icccm4-dev:arm64 libxcb-res0-dev:arm64 \
          libxcb-composite0-dev:arm64 libxcb-render0-dev:arm64 libxcb-xinput-dev:arm64 libxcb-shape0-dev:arm64 \
          libxcb-xfixes0-dev:arm64 libxcb-xkb-dev:arm64 libxcb-randr0-dev:arm64 libxcb-present-dev:arm64 \
          libxcb-sync-dev:arm64 libxcb-dri3-dev:arm64 libxcb-shm0-dev:arm64 libxcb-render-util0-dev:arm64 \
          libxcb-cursor-dev:arm64 xwayland
        apt-get clean
        # xwayland.pc only names the /usr/bin/Xwayland path + features (arch-independent); the arm64 package conflicts.
        mkdir -p "$STATE/pc" && cp /usr/lib/x86_64-linux-gnu/pkgconfig/xwayland.pc "$STATE/pc/"
        export PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig:$STATE/pc PKG_CONFIG_SYSROOT_DIR=/
        meson setup "$STATE/build" "$STATE/src/wlroots" --cross-file "$ROOT/scripts/cross/aarch64-linux-gnu.ini" \
          --prefix=/opt/wlr-lodos --libdir=lib --buildtype=release \
          -Dbackends=drm,libinput -Dxwayland=enabled -Drenderers=gles2,vulkan -Dexamples=false
        ninja -C "$STATE/build"
        aarch64-linux-gnu-strip --strip-unneeded "$STATE/build/libwlroots-0.18.so"
    '
LIB=$(find "$STATE/build" -maxdepth 1 -name 'libwlroots-0.18.so*' -type f | head -1)
[ -n "$LIB" ] || { echo "libwlroots-0.18.so not produced" >&2; exit 1; }
cp -f "$LIB" "$OUT/libwlroots-0.18.so"
file "$OUT/libwlroots-0.18.so"
echo "WLR_EXPORTS=$(nm -D --defined-only "$OUT/libwlroots-0.18.so" | grep -c ' T wlr_')"
