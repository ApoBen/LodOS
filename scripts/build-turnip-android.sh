#!/usr/bin/env bash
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

mkdir -p "$BUILD"
export PATH="$TOOLBIN:$PATH"
if [ ! -f "$BUILD/build.ninja" ]; then
    meson setup "$BUILD" "$SRC" \
        --cross-file "$CROSS" \
        --prefix="$BUILD/install" --libdir=lib --buildtype=release \
        -Dplatforms=android -Dandroid-stub=true \
        -Dgallium-drivers= -Dvulkan-drivers=freedreno \
        -Dfreedreno-kmds=kgsl -Dbuildtype=release \
        -Dllvm=disabled -Dshared-glapi=disabled -Dgbm=disabled \
        -Degl=disabled -Dgles1=disabled -Dgles2=disabled -Dglx=disabled \
        -Dopengl=false -Dshader-cache=disabled -Dtests=false \
        -Dvalgrind=disabled -Dlmsensors=disabled -Dlibunwind=disabled
else
    meson configure "$BUILD"
fi
ninja -C "$BUILD"

LIB="$BUILD/install/lib/libvulkan_freedreno.so"
if [ ! -s "$LIB" ]; then
    # Some Mesa/Meson combinations leave the driver in the build tree until install.
    ninja -C "$BUILD" install
fi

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
