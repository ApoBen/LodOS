#!/usr/bin/env bash
# Build libvulkan_renderer.so with video R/B swap fix (T646)
set -euo pipefail

ANDROID_NDK_ROOT="${ANDROID_NDK_ROOT:-$HOME/Android/Sdk/ndk/27.2.12479018}"
BUILD_DIR="/tmp/vulkan_renderer_build_$$"
GAME_NATIVE_SRC="/mnt/SSD/LodOS/third_party/src/GameNative"

mkdir -p "$BUILD_DIR/build" && cd "$BUILD_DIR/build"

echo "Building vulkan_renderer from $GAME_NATIVE_SRC..."
"$ANDROID_NDK_ROOT"/cmake/3.22.1/toolchains/llvm/prebuilt/linux-x86_64/bin/cmake" \
    -S "$GAME_NATIVE_SRC/app/src/main/cpp" \
    -B build \
    -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_ROOT/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI=arm64-v8a \
    -DANDROID_PLATFORM=android-24 \
    -DCMAKE_BUILD_TYPE=Release

"$ANDROID_NDK_ROOT"/cmake/3.22.1/toolchains/llvm/prebuilt/linux-x86_64/bin/cmake" --build build --target vulkan_renderer -j$(nproc)

echo "Copying libvulkan_renderer.so to android/winlator/src/main/jniLibs/arm64-v8a/..."
cp -v build/android/app/src/main/cpp/libvulkan_renderer.so \
    /mnt/SSD/LodOS/android/winlator/src/main/jniLibs/arm64-v8a/libvulkan_renderer.so

echo "Done. Building with: cmake ... && cmake --build build --target vulkan_renderer"
rm -rf "$BUILD_DIR"
