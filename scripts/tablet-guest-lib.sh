#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Shared tablet guest setup (T144/T151/T161/T162): Debian trixie arm64 proot rootfs on the
# tablet with the glibc Turnip Vulkan ICD for Mesa zink. Source this file; the caller must
# run with `set -euo pipefail`. Provides: ROOT, ADB, L, PROOT_DIR, RFS, TB, DOC,
# lodos_guest_prepare (rootfs + proot + ICD push) and guest <shell-cmd>.
# Usage: source scripts/tablet-guest-lib.sh; TABLET_SERIAL=<tablet-serial> must be set
# Needs: phone (tablet), pc (build helpers)
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT" || exit 1
source orch/env.sh
[ -n "${TABLET_SERIAL:-}" ] || { echo "TABLET_SERIAL is required" >&2; exit 1; }
ADB=(adb -s "$TABLET_SERIAL")
L=/data/local/tmp/lodos-tab
PROOT_DIR=$L/proot
RFS=$L/rootfs/debian
TB=build/rootfs/debian-trixie-arm64.tar.xz
# shellcheck disable=SC2034  # used by callers after sourcing
DOC=docs/research/turnip-tablet.md

lodos_guest_prepare() {
  [ -s build/turnip-glibc/libvulkan_freedreno.so ] || bash scripts/build-turnip-glibc.sh
  [ -f "$TB" ] || bash scripts/fetch-rootfs.sh
  [ -f build/proot/arm64/libproot.so ] || bash scripts/build-proot.sh

  # Same rootfs/proot preparation as scripts/tablet-guest-turnip.sh (T144).
  "${ADB[@]}" shell "mkdir -p $PROOT_DIR $L/tmp $L/rootfs $L/shm"
  for f in libproot.so libproot-loader.so; do
    "${ADB[@]}" push "build/proot/arm64/$f" "$PROOT_DIR/$f" >/dev/null
    "${ADB[@]}" shell "chmod 755 $PROOT_DIR/$f"
  done
  local sha tgz unpack done_sha
  sha=$(sha256sum "$TB" | cut -d' ' -f1)
  tgz=build/rootfs/debian-trixie-arm64-tablet.tar.gz
  if [ ! -f "$tgz" ] || [ "$(cat "$tgz.src-sha" 2>/dev/null || true)" != "$sha" ]; then
    unpack=build/rootfs/tablet-unpack
    rm -rf "$unpack"
    mkdir -p "$unpack"
    tar -xJf "$TB" -C "$unpack"
    # Toybox tar cannot create hardlinks under this Android security context.
    tar --hard-dereference -czf "$tgz.part" -C "$unpack" .
    rm -rf "$unpack"
    mv "$tgz.part" "$tgz"
    echo "$sha" > "$tgz.src-sha"
  fi
  done_sha=$("${ADB[@]}" shell "cat $RFS/.lodos-rootfs-sha 2>/dev/null" | tr -d '\r' || true)
  if [ "$done_sha" != "$sha" ]; then
    "${ADB[@]}" push "$tgz" "$L/rootfs/debian.tar.gz" >/dev/null
    "${ADB[@]}" shell "rm -rf $RFS && mkdir -p $RFS && cd $L/rootfs && toybox tar -xzf debian.tar.gz -C debian"
    "${ADB[@]}" shell "rm -f $L/rootfs/debian.tar.gz; rm -f $RFS/etc/resolv.conf; \
      printf 'nameserver 8.8.8.8\nnameserver 1.1.1.1\n' > $RFS/etc/resolv.conf; echo $sha > $RFS/.lodos-rootfs-sha"
  fi

  # T144 artifacts: glibc Turnip ICD + library (needed by zink through the Vulkan loader).
  "${ADB[@]}" shell "mkdir -p $RFS/usr/lib/aarch64-linux-gnu/lodos $RFS/usr/share/vulkan/icd.d $RFS/tmp"
  "${ADB[@]}" push build/turnip-glibc/libvulkan_freedreno.so "$RFS/usr/lib/aarch64-linux-gnu/lodos/libvulkan_freedreno.so" >/dev/null
  "${ADB[@]}" push build/turnip-glibc/freedreno_icd.json "$RFS/usr/share/vulkan/icd.d/lodos_freedreno_icd.json" >/dev/null
}

# Run a shell command inside the guest (proot, root uid, /root cwd, no seccomp).
guest() {
  local cmd=$1 q
  q=$(printf '%s' "$cmd" | sed "s/'/'\\\\''/g")
  "${ADB[@]}" shell "mkdir -p $L/shm && chmod 1777 $L/shm && cd $L && \
    PROOT_NO_SECCOMP=1 PROOT_LOADER=$PROOT_DIR/libproot-loader.so PROOT_TMP_DIR=$L/tmp \
    $PROOT_DIR/libproot.so -0 -r $RFS --link2symlink --sysvipc --kill-on-exit \
    -b /dev -b $L/shm:/dev/shm -b /proc -b /sys -b /dev/kgsl-3d0 ${EXTRA_BINDS:-} -w /root \
    /usr/bin/env -i HOME=/root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin TERM=xterm \
    /bin/sh -c '$q'"
}
