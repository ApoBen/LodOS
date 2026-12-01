#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Install the pinned systemctl shim (docker-systemctl-replacement) as the guest
# `systemctl` (T285). usage: scripts/install-systemctl-shim.sh <rootfs-dir>
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/third_party/systemctl-replacement/systemctl3.py"

[ $# -eq 1 ] || { echo "usage: $0 <rootfs-dir>" >&2; exit 2; }
RFS=$1
[ -d "$RFS" ] || { echo "no such rootfs: $RFS" >&2; exit 1; }

[ -f "$SRC" ] || "$ROOT/scripts/fetch-systemctl-shim.sh"

case "$RFS" in */) RFS=${RFS%/} ;; esac
for py in usr/bin/python3 bin/python3 usr/local/bin/python3; do
  [ -x "$RFS/$py" ] && break; py=
done
if [ -z "$py" ]; then
  echo "error: guest $RFS has no python3; install python3-minimal in the guest" >&2
  echo "       (it is in the scripts/guest-setup.sh PKGS list)" >&2
  exit 1
fi

install -D -m 755 "$SRC" "$RFS/usr/local/bin/systemctl"
echo "systemctl shim -> $RFS/usr/local/bin/systemctl (python3: /$py)"
