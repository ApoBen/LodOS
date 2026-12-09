#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Usage: TABLET_SERIAL=<tablet-serial> [GLMARK2_SIZE=1280x720] [GLMARK2_BENCH=] scripts/tablet-glmark2.sh
# Needs: phone (tablet), gpu (Adreno/Turnip)
# Copyright (C) 2026 LodOS contributors
# T162: glmark2 score on the tablet guest via Mesa zink -> glibc Turnip -> KGSL.
# glmark2 is built in the guest from pinned upstream source with the null-glesv2 flavor:
# EGL surfaceless platform + --off-screen FBO. No display server or window-system WSI is
# needed (the glibc Turnip build has no Wayland/X11 WSI). Guest/ICD setup is shared with
# scripts/tablet-guest-zink.sh via scripts/tablet-guest-lib.sh. No software fallback.
set -euo pipefail
source "$(dirname "$0")/tablet-guest-lib.sh"

GM_REPO=https://github.com/glmark2/glmark2.git
GM_REF=22c527cb0556f3a1ac4445aaa52cc532760928d5   # 2023.01-48, GPL-3.0
GM_SRC=third_party/src/glmark2
GM_TAR=build/glmark2/glmark2-$GM_REF.tar
GM_PREFIX=/opt/lodos-glmark2
GM_BIN=$GM_PREFIX/bin/glmark2-es2-null
SIZE=${GLMARK2_SIZE:-1280x720}
BENCH=${GLMARK2_BENCH:-}   # empty = default full scene set; else e.g. "build:duration=5,texture"

# Fetch pinned source (third_party/src is gitignored) and export it as a tarball for the guest.
if [ ! -d "$GM_SRC/.git" ]; then
  mkdir -p third_party/src
  git clone -q "$GM_REPO" "$GM_SRC"
fi
git -C "$GM_SRC" cat-file -e "$GM_REF^{commit}" 2>/dev/null || git -C "$GM_SRC" fetch -q origin
git -C "$GM_SRC" checkout -q --detach "$GM_REF"
mkdir -p build/glmark2
git -C "$GM_SRC" archive --format=tar --prefix=glmark2/ -o "$ROOT/$GM_TAR" "$GM_REF"

lodos_guest_prepare
"${ADB[@]}" push "$GM_TAR" "$RFS/tmp/glmark2.tar" >/dev/null

# Install build deps only if missing (proot guest is root).
guest 'export DEBIAN_FRONTEND=noninteractive; need=""; for p in gcc g++ meson ninja-build pkg-config python3 libjpeg-dev libpng-dev libegl-dev libgles-dev libegl-mesa0 libgl1-mesa-dri libvulkan1; do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done; [ -z "$need" ] || { apt-get update -q && apt-get install -y -q --no-install-recommends $need; }'

# Build/install glmark2 in the guest once per pinned ref.
done_ref=$(guest "cat $GM_PREFIX/.lodos-glmark2-ref 2>/dev/null || true" | tr -d '\r')
if [ "$done_ref" != "$GM_REF" ]; then
  guest "rm -rf /tmp/glmark2-src /tmp/glmark2-build && mkdir -p /tmp/glmark2-src && tar -xf /tmp/glmark2.tar -C /tmp/glmark2-src && cd /tmp/glmark2-src/glmark2 && meson setup /tmp/glmark2-build -Dflavors=null-glesv2 --buildtype=release --prefix=$GM_PREFIX && ninja -C /tmp/glmark2-build && ninja -C /tmp/glmark2-build install && echo $GM_REF > $GM_PREFIX/.lodos-glmark2-ref"
fi

# Full default scene set unless GLMARK2_BENCH selects a subset. --off-screen is required by the null backend.
BARG=""
[ -z "$BENCH" ] || BARG="-b $BENCH"
set +e
O=$(guest "cd /tmp && VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lodos_freedreno_icd.json MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink EGL_PLATFORM=surfaceless timeout 30m $GM_BIN --off-screen -s $SIZE $BARG" 2>&1)
rc=$?
set -e
O=${O//$TABLET_SERIAL/<serial>}
echo "$O"
[ "$rc" = 0 ] || { echo "glmark2 rc=$rc"; exit 1; }

# Record results in the research doc (idempotent: replaces any previous T162 section).
DOC_TMP=$(mktemp)
awk '/^## glmark2 \(T162\)$/{skip=1; next} /^## /{skip=0} !skip' "$DOC" > "$DOC_TMP"
{
  echo
  echo '## glmark2 (T162)'
  echo
  echo "glmark2 $GM_REF (upstream 2023.01-48, GPL-3.0), flavor \`null-glesv2\`, built in the guest with meson."
  echo "Run: \`glmark2-es2-null --off-screen -s $SIZE${BENCH:+ -b \"$BENCH\"}\` (${BENCH:-default full scene set})."
  echo 'Backend: EGL surfaceless (`EGL_PLATFORM_SURFACELESS_MESA`), off-screen FBO, no display server.'
  echo 'Renderer: Mesa zink over the glibc Turnip ICD (`VK_ICD_FILENAMES`, `MESA_LOADER_DRIVER_OVERRIDE=zink`, `GALLIUM_DRIVER=zink`, `/dev/kgsl-3d0` bound).'
  echo
  echo '```text'
  echo "$O"
  echo '```'
} >> "$DOC_TMP"
mv "$DOC_TMP" "$DOC"
echo "wrote $DOC section"
