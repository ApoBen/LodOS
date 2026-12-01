#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# D34 / T270: inject the wlroots AHB allocator (native/wlr-ahb/lodos_ahb.{c,h}) and the reused
# ICD AHB WSI client (native/vk-bridge/icd/{wsi_ahb_swap,ahb_wsi_*}) into a wlroots source tree.
# Usage: wlr-ahb-inject.sh <wlroots-src-dir>   (run only on a work copy, never build/wlroots-src)
# Idempotent: files are overwritten, meson.build block is appended once (marker '# lodos-ahb').
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DST=${1:?usage: wlr-ahb-inject.sh <wlroots-src-dir>}
M=$DST/render/meson.build
[ -f "$M" ] || { echo "wlr-ahb-inject: missing $M" >&2; exit 1; }

A=$ROOT/native/wlr-ahb
I=$ROOT/native/vk-bridge/icd
D=$DST/render/lodos_ahb
mkdir -p "$D"
cp "$A/lodos_ahb.c" "$A/lodos_ahb.h" "$D/"
cp "$I/wsi_ahb_swap.c" "$I/wsi_ahb_swap.h" "$I/ahb_wsi_select.c" "$I/ahb_wsi_select.h" \
   "$I/ahb_wsi_client.c" "$I/ahb_wsi_client.h" "$I/ahb_wsi_proto.c" "$I/ahb_wsi_proto.h" "$D/"

# shortcut: include dir is declared but not added to wlr_inc (top-level meson.build defines it after
# subdir('render')); lodos_ahb.c includes its siblings by relative path, so compile needs nothing more.
if ! grep -q '# lodos-ahb' "$M"; then
  cat >> "$M" <<'MESON'

# lodos-ahb: D34 AHB allocator (native/wlr-ahb) + reused ICD AHB WSI client (scripts/wlr-ahb-inject.sh)
lodos_ahb_inc = include_directories('lodos_ahb')
wlr_files += files(
	'lodos_ahb/lodos_ahb.c',
	'lodos_ahb/wsi_ahb_swap.c',
	'lodos_ahb/ahb_wsi_select.c',
	'lodos_ahb/ahb_wsi_client.c',
	'lodos_ahb/ahb_wsi_proto.c',
)
MESON
fi
echo "wlr-ahb-inject: $D"
