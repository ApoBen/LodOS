#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T067: Zink Kopper Wayland EGL over LodOS ICD with no compositor DRM feedback.
# Usage: bash native/vk-bridge/test/host_zink_norender.sh (builds private Mesa on first run)
# Needs: pc, gpu
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
PREFIX="$ROOT/build/mesa-pc/install"
if [ ! -f "$PREFIX/lib/libEGL_mesa.so.0" ]; then
    "$ROOT/scripts/build-mesa-pc.sh"
fi
[ -f "$PREFIX/lib/libEGL_mesa.so.0" ] || { echo "private Mesa EGL missing at $PREFIX" >&2; exit 1; }
export LD_LIBRARY_PATH="$PREFIX/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export LIBGL_DRIVERS_PATH="$PREFIX/lib/dri"
export __EGL_VENDOR_LIBRARY_FILENAMES="$PREFIX/share/glvnd/egl_vendor.d/50_mesa.json"
export LIBGL_KOPPER_DRI2=1
# Real GPU first (runner accept has Intel /dev/dri). SwiftShader only when no render node exists.
if [ -z "${HOST_ICD:-}" ] && ! ls /dev/dri/renderD* >/dev/null 2>&1; then
    SWIFTSHADER_ICD=$(find /usr/lib -name vk_swiftshader_icd.json -print -quit 2>/dev/null || true)
    [ -z "$SWIFTSHADER_ICD" ] || export HOST_ICD="$SWIFTSHADER_ICD"
fi
export ZW_NO_DMABUF=1
export ZW_PNG="$ROOT/docs/screens/T067-eglgears-norender.png"
export ZW_FRAMES=${ZW_FRAMES:-120}
export ZW_DUMP_AFTER=${ZW_DUMP_AFTER:-100}
bash "$ROOT/native/vk-bridge/test/host_zinkwsi.sh"
[ -s "$ZW_PNG" ] || { echo "no-render screenshot missing: $ZW_PNG" >&2; exit 1; }
echo "NORENDER ok"
