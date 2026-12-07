#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Prepare LodOS's Box64/Wine game runner inside a Debian guest rootfs.
set -euo pipefail
export LC_ALL=C

usage() {
  echo "usage: $0 <rootfs_dir> [--dry-run]" >&2
  exit 2
}

[[ $# -ge 1 && $# -le 2 ]] || usage
ROOTFS=${1%/}
HADES_EXE=${HADES_EXE:-/sdcard/Games/Hades/x64Vk/Hades.exe}
DRY_RUN=0
if [[ ${2:-} == --dry-run ]]; then DRY_RUN=1; elif [[ $# -eq 2 ]]; then usage; fi
[[ -n $ROOTFS ]] || ROOTFS=/

STAMP=/var/lib/lodos/gamemode-setup-v2

echo "FILES=$ROOTFS/usr/local/bin/lodos-wine-run"
echo "FILES=$ROOTFS/opt/lodos-box64-wine/bin/wine"
echo "FILES=$ROOTFS/usr/share/applications/lodos-hades.desktop"
echo "HADES_EXE=$HADES_EXE"
echo "FILES=$ROOTFS$STAMP"
if (( DRY_RUN )); then exit 0; fi

mkdir -p "$ROOTFS/usr/local/bin" "$ROOTFS/opt/lodos-box64-wine/bin" "$ROOTFS/usr/share/applications" "$ROOTFS/var/lib/lodos"
cat >"$ROOTFS/usr/local/bin/lodos-wine-run" <<'RUNNER'
#!/bin/sh
# Custom Wine runner wrapper for the LodOS glibc Box64 runtime.
set -eu
export BOX64_NOBANNER=1 BOX64_LOG=0 BOX64_DYNAREC=1
export BOX64_LD_LIBRARY_PATH=/opt/x64root/usr/lib/x86_64-linux-gnu:/opt/x64root/lib/x86_64-linux-gnu:/usr/x86_64-linux-gnu/lib
export BOX64_PATH=/opt/x64root/usr/bin:/opt/x64root/bin
export VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lodos_icd.json
export LODOS_VK_SOCK=${LODOS_VK_SOCK:-@lodos-vk-g}
if [ "${LODOS_MANGOHUD:-0}" = 1 ]; then
  export MANGOHUD=1
else
  unset MANGOHUD 2>/dev/null || true
fi
BOX64=${LODOS_BOX64:-/usr/local/bin/box64}
WINE=${LODOS_WINE:-/opt/wine/bin/wine}
exec "$BOX64" "$WINE" "$@"
RUNNER
chmod 0755 "$ROOTFS/usr/local/bin/lodos-wine-run"
ln -sfn /usr/local/bin/lodos-wine-run "$ROOTFS/opt/lodos-box64-wine/bin/wine"

cat >"$ROOTFS/usr/share/applications/lodos-hades.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Hades
Comment=Launch the imported Hades installation
Exec=/usr/local/bin/lodos-wine-run $HADES_EXE
Icon=org.lodos.GameCenter
Terminal=false
Categories=Game;
DESKTOP

touch "$ROOTFS$STAMP"
echo "configured rootfs=$ROOTFS"
