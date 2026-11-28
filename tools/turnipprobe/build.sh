#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
source orch/env.sh
CLANG="$ANDROID_NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android31-clang"
mkdir -p tools/turnipprobe
"$CLANG" -std=c11 -O2 -Wall -Wextra -Werror tools/turnipprobe/turnipprobe.c -ldl -o tools/turnipprobe/turnipprobe
