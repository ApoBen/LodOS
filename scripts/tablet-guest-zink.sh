#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Run GLES probe in tablet guest via Mesa zink over glibc Turnip Vulkan ICD
# Usage: ./tablet-guest-zink.sh (runs glesprobe, optionally --bench 600, updates $DOC)
# Needs: tablet, adb, TABLET_SERIAL environment, rootfs at /data/local/tmp/lodos/rootfs/debian
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Run GLES probe in tablet guest via Mesa zink over glibc Turnip Vulkan ICD
# Usage: ./tablet-guest-zink.sh (runs glesprobe, optionally --bench 600, updates $DOC)
# Needs: tablet, adb, TABLET_SERIAL environment, rootfs at /data/local/tmp/lodos/rootfs/debian

# Only install what is missing (T144 already provides gcc/libc6-dev/libvulkan1).
guest 'export DEBIAN_FRONTEND=noninteractive; need=""; for p in gcc libc6-dev libvulkan1 libegl-dev libgles-dev libegl-mesa0 libgl1-mesa-dri; do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done; [ -z "$need" ] || { apt-get update -q && apt-get install -y -q --no-install-recommends $need; }'
guest 'gcc -O2 -o /tmp/glesprobe /tmp/glesprobe.c -lEGL -lGLESv2'

# zink renders GL through the glibc Turnip Vulkan ICD. No software fallback.
O=$(guest 'cd /tmp && VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lodos_freedreno_icd.json MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink EGL_PLATFORM=surfaceless /tmp/glesprobe' 2>&1)
O=${O//$TABLET_SERIAL/<serial>}
echo "$O"

# Record results in the research doc (idempotent: replaces any previous T151 section).
tmp=$(mktemp)
awk '/^## Guest zink GLES \(T151\)$/{skip=1; next} /^## /{skip=0} !skip' "$DOC" > "$tmp"
{
  echo
  echo '## Guest zink GLES (T151)'
  echo
  echo 'Guest: Debian trixie arm64 proot on the tablet. Mesa zink over the glibc Turnip ICD'
  echo '(`VK_ICD_FILENAMES`, `MESA_LOADER_DRIVER_OVERRIDE=zink`, `GALLIUM_DRIVER=zink`, `EGL_PLATFORM=surfaceless`, `/dev/kgsl-3d0` bound).'
  echo
  echo '```text'
  echo "$O"
  echo '```'
} >> "$tmp"
mv "$tmp" "$DOC"
echo "wrote $DOC section"

# T161 GLES fill-rate/draw bench (opt-in: BENCH=1). Same env as the CASE run.
if [ "${BENCH:-0}" = 1 ]; then
  BO=$(guest 'cd /tmp && VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lodos_freedreno_icd.json MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink EGL_PLATFORM=surfaceless /tmp/glesprobe --bench 600' 2>&1)
  BO=${BO//$TABLET_SERIAL/<serial>}
  echo "$BO"
  tmp=$(mktemp)
  awk '/^## GLES bench \(T161\)$/{skip=1; next} /^## /{skip=0} !skip' "$DOC" > "$tmp"
  {
    echo
    echo '## GLES bench (T161)'
    echo
    echo 'glesprobe `--bench 600`: 1280x720 RGBA8 FBO, 8 blended fullscreen textured quads/frame, glFinish every 60 frames.'
    echo
    echo '```text'
    echo "$BO"
    echo '```'
  } >> "$tmp"
  mv "$tmp" "$DOC"
  echo "wrote $DOC bench section"
fi
