#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Install guest/gamecenter into a Debian guest rootfs directory.
# usage: scripts/install-gamecenter.sh <rootfs_dir>
set -euo pipefail

if [ $# -ne 1 ]; then
  echo "usage: $0 <rootfs_dir>" >&2
  exit 2
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/guest/gamecenter"
RFS=${1%/}

[ -d "$RFS/usr" ] || { echo "invalid rootfs dir: $RFS" >&2; exit 1; }

install -d -m 755 "$RFS/opt/lodos-gamecenter/lodos_gamecenter"
for f in "$SRC"/lodos_gamecenter/*.py; do
  install -m 644 "$f" "$RFS/opt/lodos-gamecenter/lodos_gamecenter/$(basename "$f")"
done

install -D -m 755 "$SRC/lodos-gamecenter" "$RFS/usr/local/bin/lodos-gamecenter"
install -D -m 755 "$SRC/lodos-launch-game" "$RFS/usr/local/bin/lodos-launch-game"
install -D -m 755 "$SRC/lodos-pin-android" "$RFS/usr/local/bin/lodos-pin-android"
install -D -m 644 "$SRC/data/org.lodos.GameCenter.desktop" "$RFS/usr/share/applications/org.lodos.GameCenter.desktop"
install -D -m 644 "$SRC/data/org.lodos.GameCenter.svg" "$RFS/usr/share/icons/hicolor/scalable/apps/org.lodos.GameCenter.svg"
if command -v gtk-update-icon-cache >/dev/null 2>&1 && [ -f "$RFS/usr/share/icons/hicolor/index.theme" ]; then
  gtk-update-icon-cache -q -f -t "$RFS/usr/share/icons/hicolor" || rm -f "$RFS/usr/share/icons/hicolor/icon-theme.cache"
else
  # stale hicolor icon-theme.cache hides our new icon (phosh showed "?"); GTK rescans dirs when the cache is absent
  rm -f "$RFS/usr/share/icons/hicolor/icon-theme.cache"
fi
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q "$RFS/usr/share/applications" || true
fi
