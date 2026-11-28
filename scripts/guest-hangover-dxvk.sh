#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Guest-side installer: DXVK 2.7.1 (taken from the Hangover 11.16 tar, T195) into a Wine prefix
# that runs under Hangover ARM64EC + FEX (x86-64 PE in system32, i386 PE in syswow64).
#
# usage: guest-hangover-dxvk.sh [WINEPREFIX]
#   WINEPREFIX  default: $HOME/.wine
#   DXVK_DIR    source dir holding x64/ and x32/ (default: <repo>/build/hangover/dxvk/dxvk-v2.7.1 on PC)
#   DXVK_ARCH   x64|arm64ec: which dir feeds system32 (default: arm64ec if $DXVK_DIR/arm64ec
#               exists, else x64). x64 = FEX-translated; arm64ec = native ARM64EC (CHPE, T200).
#   WINE        wine binary used for `reg add` (default: wine)
#   DRY_RUN=1   print every cp / reg command, touch nothing
#   VKD3D=1     also install vkd3d-proton (D3D12): x64/d3d12*.dll -> system32,
#               x86/d3d12*.dll -> syswow64, overrides native. Default 0 (off).
#   VKD3D_DIR   source dir holding x64/ and x86/ (default: <repo>/build/hangover/vkd3d/vkd3d-proton-3.1)
#               DRY_RUN prints `VKD3D_COPY <src> -> <dst>` for each planned copy.
#
# DLL arch map (verified on the PC copy with `file`):
#   x64/  = PE32+ x86-64  -> $WINEPREFIX/drive_c/windows/system32
#   x32/  = PE32  i386    -> $WINEPREFIX/drive_c/windows/syswow64
#   arm64ec/ = PE32+ machine x86-64 (0x8664, same as x64/) + CHPE metadata (arm64ec=yes
#              per tools/pe-chpe.py, T200); used for system32 when DXVK_ARCH=arm64ec.
#   aarch64/ = PE32+ ARM64 (pure native arm64); NOT used here (no native ARM64 Windows side).
#
# Guest path: the tar is extracted on the PC only. To run in the guest, copy the
# dxvk-v2.7.1/ directory to the guest and run with DXVK_DIR=<that dir>.
set -euo pipefail

SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
DXVK_DIR="${DXVK_DIR:-$SELF_DIR/../build/hangover/dxvk/dxvk-v2.7.1}"
WINEPREFIX="${1:-${WINEPREFIX:-$HOME/.wine}}"
export WINEPREFIX
WINE="${WINE:-wine}"
DRY_RUN="${DRY_RUN:-0}"
DLLS=(d3d8 d3d9 d3d10core d3d11 dxgi)
OVERRIDES=(d3d8 d3d9 d3d10core d3d11 dxgi)

if [ -z "${DXVK_ARCH:-}" ]; then
  if [ -d "$DXVK_DIR/arm64ec" ]; then DXVK_ARCH=arm64ec; else DXVK_ARCH=x64; fi
fi
case "$DXVK_ARCH" in
  x64|arm64ec) ;;
  *) echo "DXVK_ARCH must be x64 or arm64ec (got '$DXVK_ARCH')" >&2; exit 1 ;;
esac

SYS64="$WINEPREFIX/drive_c/windows/system32"
SYS32="$WINEPREFIX/drive_c/windows/syswow64"

run() {
  if [ "$DRY_RUN" = 1 ]; then
    printf '[dry] %s\n' "$*"
  else
    "$@"
  fi
}

[ -d "$DXVK_DIR/$DXVK_ARCH" ] && [ -d "$DXVK_DIR/x32" ] || {
  echo "DXVK_DIR=$DXVK_DIR has no $DXVK_ARCH/ and x32/ dirs" >&2; exit 1; }

if [ "$DRY_RUN" != 1 ]; then
  [ -d "$SYS64" ] && [ -d "$SYS32" ] || {
    echo "not a Wine prefix (missing $SYS64 or $SYS32); run wineboot first" >&2; exit 1; }
fi

echo "# DXVK_DIR=$DXVK_DIR DXVK_ARCH=$DXVK_ARCH"
echo "# WINEPREFIX=$WINEPREFIX DRY_RUN=$DRY_RUN"

for d in "${DLLS[@]}"; do
  for pair in "$DXVK_ARCH:$SYS64" "x32:$SYS32"; do
    src_arch="${pair%%:*}"; dst="${pair#*:}"
    src="$DXVK_DIR/$src_arch/$d.dll"
    [ -f "$src" ] || { echo "missing $src" >&2; exit 1; }
    run cp -f "$src" "$dst/$d.dll"
  done
done

for d in "${OVERRIDES[@]}"; do
  run "$WINE" reg add 'HKCU\Software\Wine\DllOverrides' /v "$d" /d native /f
done

# vkd3d-proton (T203, optional): D3D12. Upstream x64/x86 PE reused as-is (LGPL-2.1).
#   x64/d3d12.dll + x64/d3d12core.dll -> system32 (x86-64, run through FEX)
#   x86/d3d12.dll + x86/d3d12core.dll -> syswow64 (i386, run through wow64 FEX)
VKD3D="${VKD3D:-0}"
VKD3D_DIR="${VKD3D_DIR:-$SELF_DIR/../build/hangover/vkd3d/vkd3d-proton-3.1}"
VKD3D_DLLS=(d3d12 d3d12core)

if [ "$VKD3D" = 1 ]; then
  [ -d "$VKD3D_DIR/x64" ] && [ -d "$VKD3D_DIR/x86" ] || {
    echo "VKD3D_DIR=$VKD3D_DIR has no x64/ and x86/ dirs" >&2; exit 1; }
  echo "# VKD3D_DIR=$VKD3D_DIR VKD3D=1"
  for d in "${VKD3D_DLLS[@]}"; do
    for pair in "x64:$SYS64" "x86:$SYS32"; do
      src_arch="${pair%%:*}"; dst="${pair#*:}"
      src="$VKD3D_DIR/$src_arch/$d.dll"
      [ -f "$src" ] || { echo "missing $src" >&2; exit 1; }
      if [ "$DRY_RUN" = 1 ]; then
        printf 'VKD3D_COPY %s -> %s\n' "$src" "$dst/$d.dll"
      else
        cp -f "$src" "$dst/$d.dll"
      fi
    done
  done
  for d in "${VKD3D_DLLS[@]}"; do
    run "$WINE" reg add 'HKCU\Software\Wine\DllOverrides' /v "$d" /d native /f
  done
fi

echo "# done"
