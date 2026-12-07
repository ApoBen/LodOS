#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Install guest/sudo shim (/usr/local/bin/sudo + pkexec) into a Debian guest rootfs directory.
# usage: scripts/install-sudo-shim.sh <rootfs_dir>
set -euo pipefail

if [ $# -ne 1 ]; then
  echo "usage: $0 <rootfs_dir>" >&2
  exit 2
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/guest/sudo/sudo"
RFS=${1%/}

[ -d "$RFS/usr" ] || { echo "invalid rootfs dir: $RFS" >&2; exit 1; }
[ -f "$SRC" ] || { echo "missing sudo shim: $SRC" >&2; exit 1; }

install -D -m 755 "$SRC" "$RFS/usr/local/bin/sudo"
install -D -m 755 "$SRC" "$RFS/usr/local/bin/pkexec"
rm -f "$RFS/usr/bin/sudo" "$RFS/usr/bin/pkexec"
