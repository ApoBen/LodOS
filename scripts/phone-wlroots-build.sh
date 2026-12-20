#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Purpose: build patched wlroots 0.18.2 natively inside the phone Debian proot guest, install to /opt/wlr-lodos.
# Usage: bash scripts/phone-wlroots-build.sh   (env: ANDROID_SERIAL; idempotent via /opt/wlr-lodos/PATCH_SHA)
# Needs: phone
# T202: patched wlroots 0.18.2 (LODOS no-DRM GLES/SHM readback patch 0001 + layer-shell revert 0002 + T289 AHB zero-copy present 0003)
# built natively for aarch64 inside the PHONE guest (Debian trixie arm64 proot). Same upstream commit,
# meson options and patches as scripts/tablet-wlroots-build.sh (T165/T192). Installs to /opt/wlr-lodos
# inside the guest rootfs. Idempotent via /opt/wlr-lodos/PATCH_SHA.
# Prints WLR_LIB=... and WLR_EXPORTS=... on success. Uses ANDROID_SERIAL only.
set -euo pipefail
source "$(dirname "$0")/phone-guest-lib.sh"

WLR_REPO=$ROOT/build/wlroots-src            # pinned upstream 0.18.2 checkout (T090/T096)
WLR_REF=cda69b696d65a53d5d5e75dfed059a3803e0d700
PATCH=$ROOT/patches/wlroots/0001-lodos-nodrm-gles2-shm-readback.patch
PATCH2=$ROOT/patches/wlroots/0002-revert-layer-shell-0-dimension-anchor-check.patch
PATCH3=$ROOT/patches/wlroots/0003-lodos-ahb-zero-copy-present.patch
PATCH4=$ROOT/patches/wlroots/0004-lodos-nodrm-linux-dmabuf-v3.patch
PATCH5=$ROOT/patches/wlroots/0005-lodos-virtual-mode-refresh.patch
PATCH6=$ROOT/patches/wlroots/0006-lodos-touch-follow-output-transform.patch
PREFIX=/opt/wlr-lodos

[ -d "$WLR_REPO/.git" ] || { echo "wlroots source missing: $WLR_REPO (run T090 PC build first)" >&2; exit 1; }
[ -s "$PATCH" ] || { echo "patch missing: $PATCH" >&2; exit 1; }
[ -s "$PATCH2" ] || { echo "patch missing: $PATCH2" >&2; exit 1; }
[ -s "$PATCH3" ] || { echo "patch missing: $PATCH3" >&2; exit 1; }
[ -s "$PATCH4" ] || { echo "patch missing: $PATCH4" >&2; exit 1; }
[ -s "$PATCH5" ] || { echo "patch missing: $PATCH5" >&2; exit 1; }
[ -s "$PATCH6" ] || { echo "patch missing: $PATCH6" >&2; exit 1; }
git -C "$WLR_REPO" cat-file -e "$WLR_REF^{commit}" || { echo "pinned wlroots commit missing" >&2; exit 1; }
PATCH_SHA=$(cat "$PATCH" "$PATCH2" "$PATCH3" "$PATCH4" "$PATCH5" "$PATCH6" "$ROOT"/scripts/wlr-ahb-inject.sh "$ROOT"/native/wlr-ahb/lodos_ahb.* "$ROOT"/native/vk-bridge/icd/wsi_ahb_swap.* "$ROOT"/native/vk-bridge/icd/ahb_wsi_* | sha256sum | cut -c1-64)

# The guest rootfs comes from scripts/phone-guest-panvk.sh (T171); this script needs it to exist.
"${ADB[@]}" shell "test -d $RFS/usr" || { echo "guest rootfs missing: run scripts/phone-guest-panvk.sh first" >&2; exit 1; }
guest 'export DEBIAN_FRONTEND=noninteractive; need=""; for p in binutils; do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done; [ -z "$need" ] || { apt-get update -q && apt-get install -y -q --no-install-recommends $need; }' >/dev/null

# Idempotency: skip the (long) build when the installed lib matches this patch sha.
have=$(guest "cat $PREFIX/PATCH_SHA 2>/dev/null; test -f $PREFIX/lib/libwlroots-0.18.so && echo LIBOK" | tr -d '\r' || true)
if grep -q "^$PATCH_SHA\$" <<<"$have" && grep -q '^LIBOK$' <<<"$have"; then
  echo "T202: wlroots up to date (patch $PATCH_SHA), skipping build"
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
  cp "$PATCH3" "$TMPD/lodos3.patch"
  cp "$PATCH4" "$TMPD/lodos4.patch"
  cp "$PATCH5" "$TMPD/lodos5.patch"
  cp "$PATCH6" "$TMPD/lodos6.patch"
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
  libvulkan-dev glslang-tools hwdata libdisplay-info-dev libliftoff-dev \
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
patch -d /tmp/wlroots-src/wlroots -p1 < /tmp/lodos3.patch
patch -d /tmp/wlroots-src/wlroots -p1 < /tmp/lodos4.patch
patch -d /tmp/wlroots-src/wlroots -p1 < /tmp/lodos5.patch
patch -d /tmp/wlroots-src/wlroots -p1 < /tmp/lodos6.patch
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
echo "T202 build_seconds=$((end - start))"
GUEST
  "${ADB[@]}" push "$TMPD/wlroots.tar" "$RFS/tmp/wlroots.tar" >/dev/null
  "${ADB[@]}" push "$TMPD/lodos.patch" "$RFS/tmp/lodos.patch" >/dev/null
  "${ADB[@]}" push "$TMPD/lodos2.patch" "$RFS/tmp/lodos2.patch" >/dev/null
  "${ADB[@]}" push "$TMPD/lodos3.patch" "$RFS/tmp/lodos3.patch" >/dev/null
  "${ADB[@]}" push "$TMPD/lodos4.patch" "$RFS/tmp/lodos4.patch" >/dev/null
  "${ADB[@]}" push "$TMPD/lodos5.patch" "$RFS/tmp/lodos5.patch" >/dev/null
  "${ADB[@]}" push "$TMPD/lodos6.patch" "$RFS/tmp/lodos6.patch" >/dev/null
  "${ADB[@]}" push "$TMPD/build.sh" "$RFS/tmp/lodos-wlr-build.sh" >/dev/null
  rm -rf "$TMPD"
  mkdir -p build
  guest "sh /tmp/lodos-wlr-build.sh" | tr -d '\r' | tee build/phone-wlroots-build.log
  guest "echo $PATCH_SHA > $PREFIX/PATCH_SHA" >/dev/null
fi
# Report: exported wlr_ symbols and the patch marker in the installed library.
WLR_LIB=$PREFIX/lib/libwlroots-0.18.so
EXPORTS=$(guest "nm -D --defined-only $WLR_LIB | grep -c ' T wlr_'" 2>&1 | tr -dc 0-9)
echo "WLR_LIB=$WLR_LIB"
echo "WLR_EXPORTS=${EXPORTS:-0}"
