#!/usr/bin/env bash
# Build Mesa Turnip for Android arm64 with the KGSL kernel interface.
# Usage: scripts/build-turnip-android.sh (no args); ANDROID_NDK_HOME optional; -> build/turnip/libvulkan_freedreno.so.
# Needs: pc (Android NDK r30, meson, ninja, net for clone)
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Build Mesa Turnip for Android arm64 with the KGSL kernel interface.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC="$ROOT/third_party/src/mesa-turnip"
BUILD="$ROOT/build/turnip"
NDK="${ANDROID_NDK_HOME:-$HOME/development/android/ndk/30.0.16248370}"
TAG=mesa-26.2.5
COMMIT=ddaf85e353442d9d7f192fdcf1823e652e3f2ee3
TOOLBIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
CROSS="$ROOT/scripts/cross/android-arm64.ini"

if [ ! -x "$TOOLBIN/aarch64-linux-android29-clang" ]; then
    echo "Android NDK r30 toolchain not found: $TOOLBIN" >&2
    exit 1
fi

if [ ! -d "$SRC/.git" ]; then
    mkdir -p "$(dirname "$SRC")"
    git clone -q --depth 1 --branch "$TAG" https://gitlab.freedesktop.org/mesa/mesa.git "$SRC"
fi
actual=$(git -C "$SRC" rev-parse HEAD)
[ "$actual" = "$COMMIT" ] || {
    echo "Mesa source mismatch: $actual (expected $COMMIT)" >&2
    exit 1
}

# Keep the Mesa checkout pristine and apply the tracked Android ICD export fix.
PATCH="$ROOT/patches/mesa-turnip/0001-export-android-icd-symbols.patch"
if ! git -C "$SRC" apply --reverse --check "$PATCH" >/dev/null 2>&1; then
    git -C "$SRC" apply --check "$PATCH"
    git -C "$SRC" apply "$PATCH"
fi

mkdir -p "$BUILD"
export PATH="$TOOLBIN:$PATH"
if [ ! -f "$BUILD/build.ninja" ]; then
    meson setup "$BUILD" "$SRC" \
        --cross-file "$CROSS" \
        --prefix="$BUILD/install" --libdir=lib \
        -Dplatforms=android -Dandroid-stub=true \
        -Dgallium-drivers= -Dvulkan-drivers=freedreno \
        -Dfreedreno-kmds=kgsl -Dbuildtype=release \
        -Dllvm=disabled -Dshared-glapi=disabled -Dgbm=disabled \
        -Degl=disabled -Dgles1=disabled -Dgles2=disabled -Dglx=disabled \
        -Dopengl=false -Dshader-cache=disabled -Dbuild-tests=false \
        -Dvalgrind=disabled -Dlmsensors=disabled -Dlibunwind=disabled
else
    meson configure "$BUILD"
fi
ninja -C "$BUILD"
ninja -C "$BUILD" install

LIB="$BUILD/install/lib/libvulkan_freedreno.so"
test -s "$LIB"

# Stage a stable, flat output location for later app/device loading.
mkdir -p "$BUILD"
cp -f "$LIB" "$BUILD/libvulkan_freedreno.so"
cat > "$BUILD/freedreno_icd.json" <<'JSON'
{
  "file_format_version": "1.0.0",
  "ICD": {
    "library_path": "libvulkan_freedreno.so",
    "api_version": "1.4.0"
  }
}
JSON
printf 'Turnip Android arm64 build: %s\n' "$BUILD/libvulkan_freedreno.so"
