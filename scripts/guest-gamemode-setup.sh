#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Prepare Heroic and LodOS's Box64/Wine game runner inside a Debian guest rootfs.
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

STAMP=/var/lib/lodos/gamemode-setup-v1
HEROIC_VERSION=2.22.4
HEROIC_DEB="https://github.com/Heroic-Games-Launcher/HeroicGamesLauncher/releases/download/v${HEROIC_VERSION}/Heroic-${HEROIC_VERSION}-linux-arm64.deb"
APT_PACKAGES=(libnss3 libgtk-3-0 libgbm1 libasound2)

echo "FILES=$ROOTFS/usr/local/bin/lodos-wine-run"
echo "FILES=$ROOTFS/opt/lodos-box64-wine/bin/wine"
echo "FILES=$ROOTFS/usr/share/applications/lodos-gamemode.desktop"
echo "FILES=$ROOTFS/usr/share/applications/lodos-hades.desktop"
echo "HADES_EXE=$HADES_EXE"
echo "FILES=$ROOTFS$STAMP"
echo "FILES=$ROOTFS/tmp/lodos-gamemode/heroic.deb"
echo "APT_PACKAGES=${APT_PACKAGES[*]}"
echo "HEROIC_DEB=$HEROIC_DEB"
if (( DRY_RUN )); then exit 0; fi

mkdir -p "$ROOTFS/usr/local/bin" "$ROOTFS/opt/lodos-box64-wine/bin" "$ROOTFS/usr/share/applications" "$ROOTFS/var/lib/lodos"
cat >"$ROOTFS/usr/local/bin/lodos-wine-run" <<'RUNNER'
#!/bin/sh
# Heroic custom Wine runner wrapper for the LodOS glibc Box64 runtime.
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

cat >"$ROOTFS/usr/share/applications/lodos-gamemode.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Oyun Modu
Comment=Launch games with Heroic and the LodOS Box64/Wine runner
Exec=heroic
Icon=heroic
Terminal=false
Categories=Game;
DESKTOP

cat >"$ROOTFS/usr/share/applications/lodos-hades.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Hades
Comment=Launch the imported Hades installation
Exec=/usr/local/bin/lodos-wine-run $HADES_EXE
Icon=heroic
Terminal=false
Categories=Game;
DESKTOP

if [[ -e "$ROOTFS$STAMP" ]]; then
  echo "already configured (stamp present)"
  exit 0
fi

guest_arch=
if [[ -r "$ROOTFS/var/lib/dpkg/status" ]]; then
  guest_arch=$(awk 'BEGIN { RS=""; FS="\n" } { p=""; a=""; for (i=1; i<=NF; i++) { if ($i ~ /^Package: /) p=substr($i,10); if ($i ~ /^Architecture: /) a=substr($i,15) } if (p == "libc6") { print a; exit } }' "$ROOTFS/var/lib/dpkg/status")
fi
host_arch=$(dpkg --print-architecture 2>/dev/null || uname -m)
if [[ $guest_arch != arm64 ]]; then
  echo "SKIP_APT guest_arch=${guest_arch:-unknown} host_arch=$host_arch (expected Debian arm64 rootfs)"
else
  mkdir -p "$ROOTFS/tmp/lodos-gamemode"
  deb="$ROOTFS/tmp/lodos-gamemode/heroic.deb"
  if [[ ! -s $deb ]]; then curl -fL --retry 2 "$HEROIC_DEB" -o "$deb"; fi
  command -v dpkg-deb >/dev/null || { echo "dpkg-deb is required to unpack Heroic" >&2; exit 1; }
  if [[ $host_arch == arm64 ]] && command -v chroot >/dev/null 2>&1; then
    chroot "$ROOTFS" /usr/bin/env DEBIAN_FRONTEND=noninteractive apt-get update -qq
    chroot "$ROOTFS" /usr/bin/env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends /tmp/lodos-gamemode/heroic.deb
  else
    dpkg-deb -x "$deb" "$ROOTFS"
    echo "SKIP_APT host_arch=$host_arch guest_arch=$guest_arch"
  fi
fi

touch "$ROOTFS$STAMP"
echo "configured rootfs=$ROOTFS"
