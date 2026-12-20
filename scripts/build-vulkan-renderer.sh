#!/usr/bin/env bash
# Rebuild android/winlator/src/main/jniLibs/arm64-v8a/libvulkan_renderer.so (T646, T644 recipe).
# Source = GameNative's cpp CMake tree (build recipe) with LodOS's winlator/ renderer sources overlaid
# (the LodOS copy carries the per-AHB format fix). NDK from orch/env.sh (r30 here; r27+ required).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/orch/env.sh"

GN_CPP="$ROOT/third_party/src/GameNative/app/src/main/cpp"
LODOS_RENDERER="$ROOT/android/winlator/src/main/cpp/winlator"
OUT_SO="$ROOT/android/winlator/src/main/jniLibs/arm64-v8a/libvulkan_renderer.so"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/vkr-build.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

cp -r "$GN_CPP" "$WORK/cpp"
rm -rf "$WORK/cpp/winlator"
cp -r "$LODOS_RENDERER" "$WORK/cpp/winlator"

cmake -S "$WORK/cpp" -B "$WORK/build" \
    -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-26 \
    -DANDROID_STL=c++_static -DCMAKE_BUILD_TYPE=Release >"$WORK/configure.log" 2>&1 \
    || { tail -40 "$WORK/configure.log"; exit 1; }
cmake --build "$WORK/build" --target vulkan_renderer -j"$(nproc)" >"$WORK/build.log" 2>&1 \
    || { grep -E 'error|Error' "$WORK/build.log" | head -40; exit 1; }

SO="$(find "$WORK/build" -name libvulkan_renderer.so -print -quit)"
[ -n "$SO" ] || { echo "libvulkan_renderer.so not produced"; exit 1; }
cp "$SO" "$OUT_SO"
cp "$SO" "$ROOT/android/winlator/src/jniLibs/arm64-v8a/libvulkan_renderer.so"  # CMake IMPORTED path
file "$OUT_SO"
