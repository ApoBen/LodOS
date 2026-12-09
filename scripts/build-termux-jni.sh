#!/usr/bin/env bash
# Rebuild Termux terminal-emulator's PTY JNI library with 16 KB ELF segments.
# Usage: scripts/build-termux-jni.sh (no args); -> android/app/src/main/jniLibs/arm64-v8a/libtermux.so.
# Needs: pc (Android NDK, net for clone)
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Rebuild Termux terminal-emulator's PTY JNI library with 16 KB ELF segments.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
[ -n "${ANDROID_NDK:-}" ] || source "$ROOT/orch/env.sh"

SRC="$ROOT/third_party/src/termux-app"
COMMIT=6e2689f55295fa444be8ac8592c527c2c5ef3253
if [ ! -f "$SRC/terminal-emulator/src/main/jni/termux.c" ]; then
  mkdir -p "$ROOT/third_party/src"
  git clone --filter=blob:none --no-checkout https://github.com/termux/termux-app.git "$SRC"
  git -C "$SRC" checkout "$COMMIT"
fi
ACTUAL=$(git -C "$SRC" rev-parse HEAD)
[ "$ACTUAL" = "$COMMIT" ] || { echo "Unexpected Termux source revision: $ACTUAL" >&2; exit 1; }

CC="$ANDROID_NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android29-clang"
OUT="$ROOT/android/app/src/main/jniLibs/arm64-v8a/libtermux.so"
mkdir -p "$(dirname "$OUT")"
"$CC" -std=c11 -Wall -Wextra -Werror -Os -fno-stack-protector -fPIC \
  -Wl,--gc-sections -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384 \
  -shared "$SRC/terminal-emulator/src/main/jni/termux.c" -o "$OUT"
echo "Built $OUT from Termux $COMMIT"
