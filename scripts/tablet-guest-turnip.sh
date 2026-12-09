#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Run the glibc Turnip compute probe in Debian arm64 proot on the tablet.
# Usage: TABLET_SERIAL=<tablet-serial> scripts/tablet-guest-turnip.sh
# Needs: phone (tablet), gpu (Adreno/KGSL)
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
source orch/env.sh
[ -n "${TABLET_SERIAL:-}" ] || { echo "TABLET_SERIAL is required" >&2; exit 1; }
ADB=(adb -s "$TABLET_SERIAL")
L=/data/local/tmp/lodos-tab
PROOT_DIR=$L/proot
RFS=$L/rootfs/debian
TB=build/rootfs/debian-trixie-arm64.tar.xz

[ -s build/turnip-glibc/libvulkan_freedreno.so ] || bash scripts/build-turnip-glibc.sh
[ -f "$TB" ] || bash scripts/fetch-rootfs.sh
[ -f build/proot/arm64/libproot.so ] || bash scripts/build-proot.sh

# Prepare an isolated rootfs under the tablet-specific scratch directory.
"${ADB[@]}" shell "mkdir -p $PROOT_DIR $L/tmp $L/rootfs $L/shm"
for f in libproot.so libproot-loader.so; do
  "${ADB[@]}" push "build/proot/arm64/$f" "$PROOT_DIR/$f" >/dev/null
  "${ADB[@]}" shell "chmod 755 $PROOT_DIR/$f"
done
sha=$(sha256sum "$TB" | cut -d' ' -f1)
tgz=build/rootfs/debian-trixie-arm64-tablet.tar.gz
if [ ! -f "$tgz" ] || [ "$(cat "$tgz.src-sha" 2>/dev/null || true)" != "$sha" ]; then
  unpack=build/rootfs/tablet-unpack
  rm -rf "$unpack"
  mkdir -p "$unpack"
  tar -xJf "$TB" -C "$unpack"
  # Toybox tar cannot create hardlinks under this Android security context.
  # Dereference them in the transport archive; proot still supplies guest root.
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

# Explicit -s is kept on every device operation; never inherit the phone target.
"${ADB[@]}" shell "mkdir -p $RFS/usr/lib/aarch64-linux-gnu/lodos $RFS/usr/share/vulkan/icd.d $RFS/tmp"
"${ADB[@]}" push build/turnip-glibc/libvulkan_freedreno.so "$RFS/usr/lib/aarch64-linux-gnu/lodos/libvulkan_freedreno.so" >/dev/null
"${ADB[@]}" push build/turnip-glibc/freedreno_icd.json "$RFS/usr/share/vulkan/icd.d/lodos_freedreno_icd.json" >/dev/null
"${ADB[@]}" push tools/turnipprobe/turnipprobe.c "$RFS/tmp/turnipprobe.c" >/dev/null
"${ADB[@]}" push tools/turnipprobe/fill_spv.h "$RFS/tmp/fill_spv.h" >/dev/null

guest() {
  local cmd=$1 q
  q=$(printf '%s' "$cmd" | sed "s/'/'\\\\''/g")
  "${ADB[@]}" shell "mkdir -p $L/shm && chmod 1777 $L/shm && cd $L && \
    PROOT_NO_SECCOMP=1 PROOT_LOADER=$PROOT_DIR/libproot-loader.so PROOT_TMP_DIR=$L/tmp \
    $PROOT_DIR/libproot.so -0 -r $RFS --link2symlink --sysvipc --kill-on-exit \
    -b /dev -b $L/shm:/dev/shm -b /proc -b /sys -b /dev/kgsl-3d0 -w /root \
    /usr/bin/env -i HOME=/root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin TERM=xterm \
    /bin/sh -c '$q'"
}

guest 'export DEBIAN_FRONTEND=noninteractive; apt-get update -q && apt-get install -y -q --no-install-recommends gcc libc6-dev libvulkan-dev libvulkan1 vulkan-tools && gcc -O2 -Wall -Wextra -I/tmp /tmp/turnipprobe.c -ldl -o /usr/local/bin/turnipprobe-glibc'
echo '== vulkaninfo --summary (guest glibc)'
guest 'VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lodos_freedreno_icd.json vulkaninfo --summary'
echo '== turnipprobe-glibc --compute (guest glibc)'
guest 'VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lodos_freedreno_icd.json /usr/local/bin/turnipprobe-glibc /usr/lib/aarch64-linux-gnu/lodos/libvulkan_freedreno.so --compute'
