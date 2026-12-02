#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Build tawcroot (wmww/tawc tawcroot/, MIT) freestanding static binary via NDK clang.
# Extends scripts/tawcroot-spike.sh (same TAWC_COMMIT pin + patches/tawc/*.patch).
# Usage:
#   ARCH=aarch64 scripts/build-tawcroot.sh
#   ARCH=x86_64  scripts/build-tawcroot.sh
# Env:
#   ARCH           aarch64 (default; alias arm64) | x86_64
#   TAWC_COMMIT    tawc commit to build (default: a49a4075228f4801dadc1eee584aed33fe8ea4ce)
#   TAWC_NO_PATCH  if non-empty, skip patches/tawc/*.patch
#   CLEAN          if 1, pass --clean to upstream tawcroot/build.sh
# Out:
#   build/tawcroot/<arch>/tawcroot
#   stdout: TAWCROOT_BUILT arch=<arch> path=build/tawcroot/<arch>/tawcroot
set -euo pipefail
export LC_ALL=C   # upstream build.sh greps llvm-readelf English output ("Type:", "Entry")

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

ARCH="${ARCH:-${1:-aarch64}}"
case "$ARCH" in
  aarch64|arm64) ARCH="aarch64" ;;
  x86_64)        ARCH="x86_64" ;;
  *) echo "ERROR: unsupported ARCH='$ARCH' (expected aarch64 or x86_64)" >&2; exit 1 ;;
esac

[ -n "${ANDROID_NDK_HOME:-}" ] || [ -n "${ANDROID_NDK:-}" ] || source "$ROOT/orch/env.sh"
export ANDROID_NDK_HOME="${ANDROID_NDK_HOME:-${ANDROID_NDK:-}}"
if [ -z "$ANDROID_NDK_HOME" ] || [ ! -d "$ANDROID_NDK_HOME" ]; then
  echo "ERROR: ANDROID_NDK_HOME not set or missing (check orch/env.sh)" >&2
  exit 1
fi

TAWC_URL="https://github.com/wmww/tawc.git"
PIN_OLD="a49a4075228f4801dadc1eee584aed33fe8ea4ce"
TAWC_COMMIT="${TAWC_COMMIT:-$PIN_OLD}"
SRC="$ROOT/third_party/src/tawc"
OUT_REL="build/tawcroot/$ARCH/tawcroot"
OUT="$ROOT/$OUT_REL"

log() { echo "[build-tawcroot] $*" >&2; }

# 1. Clone / pin tawc (same pin & clone dir as scripts/tawcroot-spike.sh; third_party/src is gitignored).
if [ ! -d "$SRC/.git" ]; then
  mkdir -p "$ROOT/third_party/src"
  git clone -q "$TAWC_URL" "$SRC"
fi
if [ "$(git -C "$SRC" rev-parse HEAD)" != "$TAWC_COMMIT" ]; then
  git -C "$SRC" fetch -q origin "$TAWC_COMMIT" 2>/dev/null || git -C "$SRC" fetch -q origin
  git -C "$SRC" -c advice.detachedHead=false checkout -q -f "$TAWC_COMMIT"
fi
[ -n "${TAWC_NO_PATCH:-}" ] && git -C "$SRC" checkout -q -- .

# 2. Apply LodOS patches matching the pin (idempotent, same selector as scripts/tawcroot-spike.sh).
for p in "$ROOT"/patches/tawc/*.patch; do
  [ -e "$p" ] || continue
  [ -n "${TAWC_NO_PATCH:-}" ] && continue
  case "$p" in
    *-main.patch) [ "$TAWC_COMMIT" != "$PIN_OLD" ] || continue ;;
    *)            [ "$TAWC_COMMIT" = "$PIN_OLD" ] || continue ;;
  esac
  if git -C "$SRC" apply --check --reverse "$p" 2>/dev/null; then continue; fi
  log "applying $(basename "$p")"
  git -C "$SRC" apply "$p" || { log "patch failed: $p"; exit 1; }
done

# 3. Cross-build freestanding static ET_EXEC via upstream tawcroot/build.sh (NDK clang -static -nostdlib).
BUILD_ARGS=("--abi=$ARCH")
[ "${CLEAN:-0}" = "1" ] && BUILD_ARGS+=(--clean)
log "building tawcroot (arch=$ARCH commit=${TAWC_COMMIT:0:12})"
bash "$SRC/tawcroot/build.sh" "${BUILD_ARGS[@]}" >&2

BUILT="$SRC/build/tawcroot-$ARCH/libtawcroot.so"
[ -x "$BUILT" ] || { log "expected binary missing: $BUILT"; exit 1; }

mkdir -p "$(dirname "$OUT")"
install -m 0755 "$BUILT" "$OUT"
echo "TAWCROOT_BUILT arch=$ARCH path=$OUT_REL"
