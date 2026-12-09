#!/usr/bin/env bash
# Build native/lodos-wl/test/shm_fill.c for arm64 Android (API 29) -> build/lodos-wl/arm64/shm_fill.
# Usage: scripts/build-shm-fill.sh (no args).
# Needs: pc (NDK clang in PATH via orch/env.sh)
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Build native/lodos-wl/test/shm_fill.c for arm64 Android (API 29) -> build/lodos-wl/arm64/shm_fill
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source "$ROOT/orch/env.sh"

OUT="$ROOT/build/lodos-wl/arm64"
mkdir -p "$OUT"
CC="aarch64-linux-android29-clang"
STRIP="llvm-strip"

"$CC" -O2 -Wall -Wextra -fPIE -pie -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384 \
  native/lodos-wl/test/shm_fill.c \
  -llog \
  -o "$OUT/shm_fill.unstripped"
"$STRIP" -o "$OUT/shm_fill" "$OUT/shm_fill.unstripped"
rm -f "$OUT/shm_fill.unstripped"
chmod 755 "$OUT/shm_fill"
echo "-> $OUT/shm_fill ($(stat -c%s "$OUT/shm_fill") bytes)"
