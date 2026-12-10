#!/usr/bin/env bash
# Run Mali PanVK (glibc aarch64 build) + Mesa zink glesprobe inside the Debian arm64 proot guest on the PHONE, via /dev/mali0. No software renderer fallback.
# Usage: ANDROID_SERIAL=<phone> bash scripts/phone-guest-panvk.sh
# Needs: phone, adb, ADB_SERIAL environment, /dev/mali0, PanVK build in build/panvk-*

# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
#
#   DRY_RUN=1 bash scripts/phone-guest-panvk.sh                   # PC only: print every device cmd
#
# Driver build: PANVK_BUILD=<dir> if set; else build/panvk-jim-glibc (T184) if it has the lib;
# else build/panvk-kbase-glibc (T181).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
source orch/env.sh

DRY_RUN=${DRY_RUN:-0}
L=/data/local/tmp/lodos/panvk            # phone scratch dir (phone only; no tablet paths or serials)
PROOT_DIR=$L/proot
RFS=$L/rootfs/debian
TB=build/rootfs/debian-trixie-arm64.tar.xz
GUEST_PANVK=/opt/lodos-gpu/panvk         # == GuestGpuEnv.PANVK_GUEST_DIR
ICD_NAME=panfrost_icd.aarch64.json       # == GuestGpuEnv.PANVK_ICD_JSON
ICD_GUEST=$GUEST_PANVK/$ICD_NAME

# adbd: device command bound to ANDROID_SERIAL (value never printed).
adbd() {
  if [ "$DRY_RUN" = 1 ]; then echo "+ adb -s \$ANDROID_SERIAL $*"; return 0; fi
  adb -s "$ANDROID_SERIAL" "$@"
}

if [ "$DRY_RUN" != 1 ]; then
  [ -n "${ANDROID_SERIAL:-}" ] || { echo "ANDROID_SERIAL is required" >&2; exit 1; }
fi

# Driver selection.
if [ -z "${PANVK_BUILD:-}" ]; then
  if [ -s build/panvk-jim-glibc/libvulkan_panfrost.so ]; then
    PANVK_BUILD=build/panvk-jim-glibc
  else
    PANVK_BUILD=build/panvk-kbase-glibc
  fi
fi
echo "PANVK_BUILD=$PANVK_BUILD"
[ -s "$PANVK_BUILD/libvulkan_panfrost.so" ] || { echo "missing $PANVK_BUILD/libvulkan_panfrost.so" >&2; exit 1; }
[ -s "$PANVK_BUILD/$ICD_NAME" ] || { echo "missing $PANVK_BUILD/$ICD_NAME" >&2; exit 1; }

# Guest shell helper: proot Debian arm64, /dev/mali0 bound, no other ICD in the environment.
guest() {
  local cmd=$1 q
  q=$(printf '%s' "$cmd" | sed "s/'/'\\\\''/g")
  adbd shell "mkdir -p $L/shm && chmod 1777 $L/shm && cd $L && \
    PROOT_NO_SECCOMP=1 PROOT_LOADER=$PROOT_DIR/libproot-loader.so PROOT_TMP_DIR=$L/tmp \
    $PROOT_DIR/libproot.so -0 -r $RFS --link2symlink --sysvipc --kill-on-exit \
    -b /dev -b $L/shm:/dev/shm -b /proc -b /sys -b /dev/mali0 -w /root \
    /usr/bin/env -i HOME=/root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin TERM=xterm \
    /bin/sh -c '$q'"
}

# 1. /dev/mali0 must exist on the phone before anything else.
if ! adbd shell "test -e /dev/mali0"; then
  echo "MALI0_OPEN_FAIL errno=2 No such file or directory (/dev/mali0 missing)"
  exit 2
fi

# 2. Rootfs + proot (same recipe as scripts/tablet-guest-turnip.sh, phone paths).
if [ "$DRY_RUN" != 1 ]; then
  [ -f "$TB" ] || bash scripts/fetch-rootfs.sh
  [ -f build/proot/arm64/libproot.so ] || bash scripts/build-proot.sh
fi
adbd shell "mkdir -p $PROOT_DIR $L/tmp $L/rootfs $L/shm"
for f in libproot.so libproot-loader.so; do
  adbd push "build/proot/arm64/$f" "$PROOT_DIR/$f" >/dev/null
  adbd shell "chmod 755 $PROOT_DIR/$f"
done
TGZ=build/rootfs/debian-trixie-arm64-phone.tar.gz
if [ "$DRY_RUN" = 1 ]; then
  echo "+ (host) convert $TB -> $TGZ (hard-dereferenced) and push as $RFS"
  SHA=dryrun
else
  SHA=$(sha256sum "$TB" | cut -d' ' -f1)
  if [ ! -f "$TGZ" ] || [ "$(cat "$TGZ.src-sha" 2>/dev/null || true)" != "$SHA" ]; then
    UNPACK=build/rootfs/phone-unpack
    rm -rf "$UNPACK"; mkdir -p "$UNPACK"
    tar -xJf "$TB" -C "$UNPACK"
    tar --hard-dereference -czf "$TGZ.part" -C "$UNPACK" .
    rm -rf "$UNPACK"; mv "$TGZ.part" "$TGZ"; echo "$SHA" > "$TGZ.src-sha"
  fi
fi
done_sha=$(adbd shell "cat $RFS/.lodos-rootfs-sha 2>/dev/null" | tr -d '\r' || true)
if [ "$done_sha" != "$SHA" ]; then
  adbd push "$TGZ" "$L/rootfs/debian.tar.gz" >/dev/null
  adbd shell "rm -rf $RFS && mkdir -p $RFS && cd $L/rootfs && toybox tar -xzf debian.tar.gz -C debian"
  adbd shell "rm -f $L/rootfs/debian.tar.gz; rm -f $RFS/etc/resolv.conf; \
    printf 'nameserver 8.8.8.8\nnameserver 1.1.1.1\n' > $RFS/etc/resolv.conf; echo $SHA > $RFS/.lodos-rootfs-sha"
fi

# 3. Install PanVK into the guest at $GUEST_PANVK; library_path in the ICD json points there.
ICD_TMP=$(mktemp -d)
trap 'rm -rf "$ICD_TMP"' EXIT
sed "s|\"library_path\": \"[^\"]*\"|\"library_path\": \"$GUEST_PANVK/libvulkan_panfrost.so\"|" \
  "$PANVK_BUILD/$ICD_NAME" > "$ICD_TMP/$ICD_NAME"
adbd shell "mkdir -p $RFS$GUEST_PANVK $RFS/tmp"
adbd push "$PANVK_BUILD/libvulkan_panfrost.so" "$RFS$GUEST_PANVK/libvulkan_panfrost.so" >/dev/null
adbd push "$ICD_TMP/$ICD_NAME" "$RFS$ICD_GUEST" >/dev/null
adbd push tools/glesprobe/glesprobe.c "$RFS/tmp/glesprobe.c" >/dev/null

# Tiny /dev/mali0 open probe: prints MALI0_OPEN_FAIL with the real errno.
MALI_TMP=$(mktemp -d)
cat > "$MALI_TMP/mali0probe.c" <<'EOF'
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
int main(void) {
    int fd = open("/dev/mali0", O_RDWR | O_CLOEXEC);
    if (fd < 0) {
        printf("MALI0_OPEN_FAIL errno=%d %s\n", errno, strerror(errno));
        return 2;
    }
    printf("MALI0_OPEN_OK\n");
    close(fd);
    return 0;
}
EOF
adbd push "$MALI_TMP/mali0probe.c" "$RFS/tmp/mali0probe.c" >/dev/null
rm -rf "$MALI_TMP"

guest 'export DEBIAN_FRONTEND=noninteractive; need=""; for p in gcc libc6-dev libvulkan1 vulkan-tools libwayland-client0 libegl-dev libgles-dev libegl-mesa0 libgl1-mesa-dri; do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done; [ -z "$need" ] || { apt-get update -q && apt-get install -y -q --no-install-recommends $need; }'
guest 'gcc -O2 -o /tmp/mali0probe /tmp/mali0probe.c && gcc -O2 -o /tmp/glesprobe /tmp/glesprobe.c -lEGL -lGLESv2'

# 4. Open /dev/mali0 from the guest; stop on failure (no fallback).
PROBE=$(guest '/tmp/mali0probe' 2>&1) || true
if [ "$DRY_RUN" != 1 ] && grep -q 'MALI0_OPEN_FAIL' <<<"$PROBE"; then
  grep 'MALI0_OPEN_FAIL' <<<"$PROBE" | head -1
  exit 2
fi
[ "$DRY_RUN" = 1 ] || echo "$PROBE"

# 5. vulkaninfo with only the PanVK ICD.
VK_ENV="VK_ICD_FILENAMES=$ICD_GUEST"
echo "== vulkaninfo --summary (guest glibc, PanVK)"
guest "$VK_ENV vulkaninfo --summary"

# 6. glesprobe via zink over PanVK (RENDERER/BENCH lines printed unchanged).
GL_ENV="$VK_ENV MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink EGL_PLATFORM=surfaceless"
echo "== glesprobe (zink on PanVK)"
guest "cd /tmp && $GL_ENV /tmp/glesprobe"
echo "== glesprobe --bench 600 (zink on PanVK)"
guest "cd /tmp && $GL_ENV /tmp/glesprobe --bench 600"
