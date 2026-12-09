#!/usr/bin/env bash
# Shared phone guest helpers (proot Debian rootfs); source this, provides ROOT/ADB/L/RFS/guest().
# Usage: source scripts/phone-guest-lib.sh  (requires ANDROID_SERIAL; optional EXTRA_BINDS)
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Shared phone guest helpers (T202), mirror of scripts/tablet-guest-lib.sh. Source this file; the caller
# runs with `set -euo pipefail`. Scratch dir = the T171 PanVK rootfs (already has proot, Debian arm64
# and the PanVK ICD from scripts/phone-guest-panvk.sh). Provides: ROOT, ADB, L, PROOT_DIR, RFS, guest <cmd>.
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT" || exit 1
source orch/env.sh
[ -n "${ANDROID_SERIAL:-}" ] || { echo "ANDROID_SERIAL is required" >&2; exit 1; }
ADB=(adb -s "$ANDROID_SERIAL")
L=/data/local/tmp/lodos/panvk
PROOT_DIR=$L/proot
RFS=$L/rootfs/debian

# Run a shell command inside the guest (proot, root uid, /root cwd, /dev/mali0 bound, no seccomp).
guest() {
  local cmd=$1 q
  q=$(printf '%s' "$cmd" | sed "s/'/'\\\\''/g")
  "${ADB[@]}" shell "mkdir -p $L/shm && chmod 1777 $L/shm && cd $L && \
    PROOT_NO_SECCOMP=1 PROOT_LOADER=$PROOT_DIR/libproot-loader.so PROOT_TMP_DIR=$L/tmp \
    $PROOT_DIR/libproot.so -0 -r $RFS --link2symlink --sysvipc --kill-on-exit \
    -b /dev -b $L/shm:/dev/shm -b /proc -b /sys -b /dev/mali0 ${EXTRA_BINDS:-} -w /root \
    /usr/bin/env -i HOME=/root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin TERM=xterm \
    /bin/sh -c '$q'"
}
