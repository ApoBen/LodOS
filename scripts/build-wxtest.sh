#!/usr/bin/env bash
# Build native/wxtest/wxtest.c for arm64 Android (API 29) -> build/wxtest/arm64/wxtest
# Usage: scripts/build-wxtest.sh (no args)
# Needs: pc (NDK clang)
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Build native/wxtest/wxtest.c for arm64 Android (API 29) -> build/wxtest/arm64/wxtest
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source "$ROOT/orch/env.sh"

OUT="$ROOT/build/wxtest/arm64"
mkdir -p "$OUT"
CC="aarch64-linux-android29-clang"
STRIP="llvm-strip"

"$CC" -O2 -Wall -Wextra -fPIE -pie -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384 \
  native/wxtest/wxtest.c \
  -o "$OUT/wxtest.unstripped"
"$STRIP" -o "$OUT/wxtest" "$OUT/wxtest.unstripped"
rm -f "$OUT/wxtest.unstripped"
chmod 755 "$OUT/wxtest"
echo "-> $OUT/wxtest ($(stat -c%s "$OUT/wxtest") bytes)"
