#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."

bin="$(mktemp /tmp/lodos-desc-template.XXXXXX)"
trap 'rm -f "$bin"' EXIT
cc -O1 -g -fsanitize=address,undefined -pthread -ffunction-sections -fdata-sections \
    -I "$ANDROID_NDK/toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr/include" \
    -I native/vk-bridge -I native/vk-bridge/icd \
    native/vk-bridge/test/desc_template_test.c -Wl,--gc-sections -o "$bin"
"$bin"
