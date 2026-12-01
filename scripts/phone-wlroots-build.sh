#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T202: build patched wlroots 0.18.2 (LODOS no-DRM GLES/SHM readback patch + 0002 layer-shell revert)
# for the phone glibc proot guest (Debian trixie arm64). Same patches as tablet-wlroots-build.sh.
# Installs to /opt/wlr-lodos inside the guest rootfs. Idempotent via /opt/wlr-lodos/PATCH_SHA.
# Prints WLR_LIB=... and WLR_EXPORTS=... on success. Uses ANDROID_SERIAL only.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
source orch/env.sh

[ -n "${ANDROID_SERIAL:-}" ] || { echo "ANDROID_SERIAL is required" >&2; exit 1; }

ADB=(adb -s "$ANDROID_SERIAL")
L=/data/local/tmp/lodos/phone-phosh
PROOT_DIR=$L/proot
RFS=$L/rootfs/debian
WLR_REPO=$ROOT/build/wlroots-src
WLR_REF=cda69b696d65a53d5d5e75dfed059a3803e0d700
PATCH=$ROOT/patches/wlroots/0001-lodos-nodrm-gles2-shm-readback.patch
PATCH2=$ROOT/patches/wlroots/0002-revert-layer-shell-0-dimension-anchor-check.patch
PREFIX=/opt/wlr-lodos

[ -d "$WLR_REPO/.git" ] || { echo "wlroots source missing: $WLR_REPO (run T090 PC build first)" >&2; exit 1; }
[ -s "$PATCH" ] || { echo "patch missing: $PATCH" >&2; exit 1; }
[ -s "$PATCH2" ] || { echo "patch missing: $PATCH2" >&2; exit 1; }
git -C "$WLR_REPO" cat-file -e "$WLR_REF^{commit}" || { echo "pinned wlroots commit missing" >&2; exit 1; }
PATCH_SHA=$(cat "$PATCH" "$PATCH2" "$ROOT"/scripts/wlr-ahb-inject.sh "$ROOT"/native/wlr-ahb/lodos_ahb.* "$ROOT"/native/vk-bridge/icd/wsi_ahb_swap.* "$ROOT"/native/vk-bridge/icd/ahb_wsi_* | sha256sum | cut -c1-64)

# Guest setup: proot + rootfs (same as phone-guest-panvk.sh).
ADB[1]="adb -s $ANDROID_SERIAL" bash -c 'mkdir -p $L/proot $L/tmp $L/rootfs $L/shm'
for f in libproot.so libproot-loader.so; do
  ADB[1]="adb -s $ANDROID_SERIAL" bash -c 'push $ROOT/build/proot/arm64/$f $L/proot/$f && chmod 755 $L/proot/$f'
done
TB=$ROOT/build/rootfs/debian-trixie-arm64-phone.tar.gz
if [ ! -f "$TB" ] || [ "$(cat "$TB.src-sha" 2>/dev/null || true)" != "$(sha256sum "$TB" | cut -d' ' -f1)" ]; then
  bash scripts/fetch-rootfs.sh
  UNPACK=$ROOT/build/rootfs/phone-unpack
  rm -rf "$UNPACK"; mkdir -p "$UNPACK"
  tar -xJf "$TB" -C "$UNPACK"
  tar --hard-dereference -czf "$TB.part" -C "$UNPACK" .
  rm -rf "$UNPACK"; mv "$TB.part" "$TB"; echo "$(sha256sum "$TB" | cut -d' ' -f1)" > "$TB.src-sha"
fi
SHA=$(cat "$TB.src-sha" 2>/dev/null || true)
done_sha=$(adb -s $ANDROID_SERIAL shell "cat $RFS/.lodos-rootfs-sha 2>/dev/null" | tr -d '\r' || true)
if [ "$done_sha" != "$SHA" ]; then
  adb -s $ANDROID_SERIAL push "$TB" "$L/rootfs/debian.tar.gz" >/dev/null
  adb -s $ANDROID_SERIAL shell "rm -rf $RFS && mkdir -p $RFS && cd $L/rootfs && toybox tar -xzf debian.tar.gz -C debian"
  adb -s $ANDROID_SERIAL shell "rm -f $L/rootfs/debian.tar.gz; rm -f $RFS/etc/resolv.conf; \
    printf 'nameserver 8.8.8.8\nnameserver 1.1.1.1\n' > $RFS/etc/resolv.conf; echo $SHA > $RFS/.lodos-rootfs-sha"
fi

# Tools used by the accept/inspection path (file, binutils) — install if missing (idempotent).
ADB[1]="adb -s $ANDROID_SERIAL" bash -c 'export DEBIAN_FRONTEND=noninteractive; need=""; for p in file binutils; do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done; [ -z "$need" ] || { apt-get update -q && apt-get install -y -q --no-install-recommends $need; }'

# Idempotency: skip the (long) build when the installed lib matches this patch sha.
have=$(adb -s $ANDROID_SERIAL shell "cat $PREFIX/PATCH_SHA 2>/dev/null; test -f $PREFIX/lib/libwlroots-0.18.so && echo LIBOK" 2>/dev/null | tr -d '\r' || true)
if grep -q "^$PATCH_SHA\$" <<<"$have" && grep -q '^LIBOK$' <<<"$have"; then
  echo "phone-wlroots: up to date (patch $PATCH_SHA), skipping build"
else
  # Source archive at the pinned commit + patches, pushed into the guest /tmp.
  TMPD=$(mktemp -d)
  git -C "$WLR_REPO" archive --format=tar --prefix=wlroots/ -o "$TMPD/wlroots.tar" "$WLR_REF"
  # D34: unpack the archive, inject lodos_ahb into that work copy, repack (patches never touch render/meson.build).
  mkdir "$TMPD/src" && tar -xf "$TMPD/wlroots.tar" -C "$TMPD/src"
  bash "$ROOT/scripts/wlr-ahb-inject.sh" "$TMPD/src/wlroots"
  tar -cf "$TMPD/wlroots.tar" -C "$TMPD/src" wlroots
  cp "$PATCH" "$TMPD/lodos.patch"
  cp "$PATCH2" "$TMPD/lodos2.patch"
  cat > "$TMPD/build.sh" <<'GUEST'
#!/bin/sh
set -eu
export DEBIAN_FRONTEND=noninteractive
PREFIX=/opt/wlr-lodos
start=$(date +%s)
apt-get update -q
apt-get install -y -q --no-install-recommends \
  build-essential git meson ninja-build pkg-config wayland-protocols \
  libwayland-dev libdrm-dev libinput-dev libudev-dev libseat-dev \
  libxkbcommon-dev libpixman-1-dev libegl-dev libgles-dev libgbm-dev \
  libvulkan-dev glslang-tools hwdata libdisplay-info-dev \
  xwayland libxcb1-dev libxcb-errors-dev libxcb-ewmh-dev libxcb-icccm4-dev libxcb-res0-dev \
  libxcb-composite0-dev libxcb-render0-dev libxcb-xinput-dev \
  libxcb-shape0-dev libxcb-xfixes0-dev libxcb-xkb-dev libxcb-randr0-dev \
  libxcb-present-dev libxcb-sync-dev libxcb-dri3-dev libxcb-shm0-dev \
  libxcb-render-util0-dev libxcb-cursor-dev
rm -rf /tmp/wlroots-src /tmp/wlroots-build "$PREFIX"
mkdir -p /tmp/wlroots-src
tar -xf /tmp/wlroots.tar -C /tmp/wlroots-src
patch -d /tmp/wlroots-src/wlroots -p1 < /tmp/lodos.patch
patch -d /tmp/wlroots-src/wlroots -p1 < /tmp/lodos2.patch
meson setup /tmp/wlroots-build /tmp/wlroots-src/wlroots \
  --prefix="$PREFIX" --libdir=lib --buildtype=release \
  -Dbackends=drm,libinput \
  -Dxwayland=enabled \
  -Drenderers=gles2,vulkan \
  -Dexamples=false
ninja -C /tmp/wlroots-build
ninja -C /tmp/wlroots-build install
LIB=$(find "$PREFIX/lib" -maxdepth 1 -name 'libwlroots-0.18.so*' | head -1)
[ -n "$LIB" ] || { echo "no libwlroots-0.18.so installed" >&2; exit 1; }
if [ ! -e "$PREFIX/lib/libwlroots-0.18.so" ]; then cp -L "$LIB" "$PREFIX/lib/libwlroots-0.18.so"; fi
end=$(date +%s)
echo "build_seconds=$((end - start))"
GUEST
  adb -s $ANDROID_SERIAL push "$TMPD/wlroots.tar" "$L/tmp/wlroots.tar" >/dev/null
  adb -s $ANDROID_SERIAL push "$TMPD/lodos.patch" "$L/tmp/lodos.patch" >/dev/null
  adb -s $ANDROID_SERIAL push "$TMPD/lodos2.patch" "$L/tmp/lodos2.patch" >/dev/null
  adb -s $ANDROID_SERIAL push "$TMPD/build.sh" "$L/tmp/lodos-wlr-build.sh" >/dev/null
  rm -rf "$TMPD"
  adb -s $ANDROID_SERIAL shell "sh /tmp/lodos-wlr-build.sh" 2>&1 | tr -d '\r' | tee build/phone-wlroots-build.log
  adb -s $ANDROID_SERIAL shell "echo $PATCH_SHA > $PREFIX/PATCH_SHA" >/dev/null
fi

# Report: exported wlr_ symbols and the patch marker in the installed library.
WLR_LIB=$PREFIX/lib/libwlroots-0.18.so
EXPORTS=$(adb -s $ANDROID_SERIAL shell "nm -D --defined-only $WLR_LIB | grep -c ' T wlr_'" 2>&1 | tr -dc 0-9)
echo "WLR_LIB=$WLR_LIB"
echo "WLR_EXPORTS=${EXPORTS:-0}"
