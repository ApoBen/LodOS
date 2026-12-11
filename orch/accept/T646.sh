#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -q '^FIX: .\{10,\}' orch/tasks/T646.md || { echo "no FIX"; exit 1; }
grep -q 'setSwapRB(true)' android/app/src/main/java/org/lodos/app/GameActivity.kt && { echo "setSwapRB(true) still there"; exit 1; }
so=android/winlator/src/main/jniLibs/arm64-v8a/libvulkan_renderer.so; c=android/winlator/src/main/cpp/winlator/VulkanRendererContext.cpp
grep -q 'AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM' $c || { echo "no per-AHB format"; exit 1; }
[ $so -nt $c ] || { echo ".so not rebuilt after cpp edit"; exit 1; }
file $so | grep -q 'ARM aarch64' || { echo ".so not arm64"; exit 1; }
[ -x scripts/build-vulkan-renderer.sh ] || { echo "no build script"; exit 1; }
(cd android && ./gradlew -q :app:assembleDebug >/dev/null 2>&1) || { echo "build fail"; exit 1; }
echo PASS
