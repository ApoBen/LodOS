#!/usr/bin/env bash
# Cross build glibc Turnip for the Debian guest; KGSL opened by the guest process.
# Usage: scripts/build-turnip-glibc.sh (no args); LODOS_NATIVE=1 forces native build.
# Needs: pc (proot rootfs, net, cross gcc)
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Cross build glibc Turnip for the Debian guest; KGSL is opened by the guest
# process directly on Adreno devices.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC="$ROOT/third_party/src/mesa-turnip"
BUILD="$ROOT/build/turnip-glibc"
RFS="$ROOT/build/pc-rootfs"
PROOT="$ROOT/build/proot/x86_64/proot"
STATE="$ROOT/build/pc-turnip-glibc"
TAG=mesa-26.2.5
COMMIT=ddaf85e353442d9d7f192fdcf1823e652e3f2ee3
PATCH="$ROOT/patches/mesa-turnip/0001-export-android-icd-symbols.patch"
NATIVE=0
# Native build on an arm64 host (CI arm runner) or when forced: plain host toolchain, no rootfs/proot.
if [ "$(uname -m)" = aarch64 ] || [ "${LODOS_NATIVE:-0}" = 1 ]; then NATIVE=1; fi

if [ ! -d "$SRC/.git" ]; then
    mkdir -p "$(dirname "$SRC")"
    git clone -q --depth 1 --branch "$TAG" https://gitlab.freedesktop.org/mesa/mesa.git "$SRC"
fi
actual=$(git -C "$SRC" rev-parse HEAD)
[ "$actual" = "$COMMIT" ] || { echo "Mesa source mismatch: $actual (expected $COMMIT)" >&2; exit 1; }

# The Android ICD export change is needed by Mesa's aarch64 loader map too.
if ! git -C "$SRC" apply --reverse --check "$PATCH" >/dev/null 2>&1; then
    git -C "$SRC" apply --check "$PATCH"
    git -C "$SRC" apply "$PATCH"
fi

if [ "$NATIVE" = 1 ]; then
    mkdir -p "$BUILD"
    opts="--prefix=/usr --libdir=lib/aarch64-linux-gnu/lodos --buildtype=release
        -Dvulkan-drivers=freedreno -Dfreedreno-kmds=kgsl -Dgallium-drivers=
        -Dplatforms= -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dllvm=disabled
        -Dopengl=false -Dbuild-tests=false -Dvalgrind=disabled -Dlmsensors=disabled
        -Dlibunwind=disabled -Dexpat=enabled -Dzstd=enabled"
    if [ ! -f "$BUILD/build.ninja" ]; then
        meson setup "$BUILD" "$SRC" $opts
    else
        meson setup --reconfigure "$BUILD" "$SRC" $opts
    fi
    ninja -C "$BUILD"
else
    [ -x "$RFS/bin/sh" ] || { echo "PC rootfs missing; run scripts/pc-guest.sh setup first" >&2; exit 1; }
    [ -x "$PROOT" ] || bash "$ROOT/scripts/build-proot-pc.sh"
    mkdir -p "$BUILD" "$STATE/tmp" "$STATE/shm"
    chmod 1777 "$STATE/shm"

    # Debian's multiarch packages provide target headers/libraries and the GCC cross toolchain.
    PROOT_TMP_DIR="$STATE/tmp" "$PROOT" -0 -r "$RFS" --link2symlink --sysvipc \
        -b /dev -b /proc -b /sys -b "$STATE/shm:/dev/shm" -b "$ROOT:$ROOT" -w /root \
        /usr/bin/env DEBIAN_FRONTEND=noninteractive /bin/bash -ec '
            dpkg --add-architecture arm64
            apt-get update -q
            apt-get install -y -q --no-install-recommends \
              crossbuild-essential-arm64 pkg-config meson ninja-build python3-mako python3-yaml \
              libdrm-dev:arm64 libexpat1-dev:arm64 zlib1g-dev:arm64 libzstd-dev:arm64
            apt-get clean
        '

    # Meson and ninja run natively in the rootfs, while gcc and pkg-config target arm64.
    PROOT_TMP_DIR="$STATE/tmp" "$PROOT" -0 -r "$RFS" --link2symlink --sysvipc \
        -b /dev -b /proc -b /sys -b "$STATE/shm:/dev/shm" -b "$ROOT:$ROOT" -w /root \
        /usr/bin/env ROOT="$ROOT" /bin/bash -ec '
            root=$ROOT
            src=$root/third_party/src/mesa-turnip
            out=$root/build/turnip-glibc
            cross=$root/scripts/cross/aarch64-linux-gnu.ini
            # Debian does not ship a dedicated cross pkg-config wrapper. Restrict
            # lookup to target metadata so native x86_64 libraries cannot leak in.
            export PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig
            export PKG_CONFIG_SYSROOT_DIR=/
            if [ ! -f "$out/build.ninja" ]; then
              meson setup "$out" "$src" --cross-file "$cross" \
                --prefix=/usr --libdir=lib/aarch64-linux-gnu/lodos --buildtype=release \
                -Dvulkan-drivers=freedreno -Dfreedreno-kmds=kgsl -Dgallium-drivers= \
                -Dplatforms= -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dllvm=disabled \
                -Dopengl=false -Dbuild-tests=false -Dvalgrind=disabled -Dlmsensors=disabled \
                -Dlibunwind=disabled -Dexpat=enabled -Dzstd=enabled
            else
              meson setup --reconfigure "$out" "$src" --cross-file "$cross" \
                --prefix=/usr --libdir=lib/aarch64-linux-gnu/lodos --buildtype=release \
                -Dvulkan-drivers=freedreno -Dfreedreno-kmds=kgsl -Dgallium-drivers= \
                -Dplatforms= -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dllvm=disabled \
                -Dopengl=false -Dbuild-tests=false -Dvalgrind=disabled -Dlmsensors=disabled \
                -Dlibunwind=disabled -Dexpat=enabled -Dzstd=enabled
            fi
            ninja -C "$out"
        '

fi

LIB="$BUILD/src/freedreno/vulkan/libvulkan_freedreno.so"
if [ ! -s "$LIB" ]; then
    # Resolve Mesa's output path from the generated build tree for this source revision.
    LIB=$(find "$BUILD" -type f -name libvulkan_freedreno.so -print -quit)
fi
[ -n "$LIB" ] && [ -s "$LIB" ] || { echo "Turnip library not produced under $BUILD" >&2; exit 1; }
cp -f "$LIB" "$BUILD/libvulkan_freedreno.so"
# Stripped copy for the APK (assets/turnip-lodos).
mkdir -p "$ROOT/build/turnip-lodos/aarch64"
STRIP=$(command -v aarch64-linux-gnu-strip || command -v llvm-strip || ls "${ANDROID_HOME:-$HOME/Android/Sdk}"/ndk/*/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip 2>/dev/null | tail -1)
"$STRIP" --strip-unneeded -o "$ROOT/build/turnip-lodos/aarch64/libvulkan_freedreno.so" "$BUILD/libvulkan_freedreno.so"
cat > "$BUILD/freedreno_icd.json" <<'JSON'
{
  "file_format_version": "1.0.0",
  "ICD": {
    "library_path": "/usr/lib/aarch64-linux-gnu/lodos/libvulkan_freedreno.so",
    "api_version": "1.4.0"
  }
}
JSON
printf 'Turnip glibc aarch64 build: %s (%s bytes)\n' "$BUILD/libvulkan_freedreno.so" "$(stat -c %s "$BUILD/libvulkan_freedreno.so")"
