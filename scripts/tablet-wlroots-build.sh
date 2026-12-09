#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Build patched wlroots 0.18.2 (LODOS no-DRM patch) for aarch64 in tablet guest
# Usage: ./tablet-wlroots-build.sh (builds libwlroots-0.18.so, prints WLR_LIB and WLR_EXPORTS)
# Needs: tablet, adb, TABLET_SERIAL environment, rootfs at /data/local/tmp/lodos/rootfs/debian, wlroots source
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Build patched wlroots 0.18.2 (LODOS no-DRM patch) for aarch64 in tablet guest
# Usage: ./tablet-wlroots-build.sh (builds libwlroots-0.18.so, prints WLR_LIB and WLR_EXPORTS)
# Needs: tablet, adb, TABLET_SERIAL environment, rootfs at /data/local/tmp/lodos/rootfs/debian, wlroots source

WLR_REPO=$ROOT/build/wlroots-src            # pinned upstream 0.18.2 checkout (T090/T096)
WLR_REF=cda69b696d65a53d5d5e75dfed059a3803e0d700
PATCH=$ROOT/patches/wlroots/0001-lodos-nodrm-gles2-shm-readback.patch
PATCH2=$ROOT/patches/wlroots/0002-revert-layer-shell-0-dimension-anchor-check.patch  # T192: phosh home
PREFIX=/opt/wlr-lodos

[ -d "$WLR_REPO/.git" ] || { echo "wlroots source missing: $WLR_REPO (run T090 PC build first)" >&2; exit 1; }
[ -s "$PATCH" ] || { echo "patch missing: $PATCH" >&2; exit 1; }
[ -s "$PATCH2" ] || { echo "patch missing: $PATCH2" >&2; exit 1; }
git -C "$WLR_REPO" cat-file -e "$WLR_REF^{commit}" || { echo "pinned wlroots commit missing" >&2; exit 1; }
PATCH_SHA=$(cat "$PATCH" "$PATCH2" "$ROOT"/scripts/wlr-ahb-inject.sh "$ROOT"/native/wlr-ahb/lodos_ahb.* "$ROOT"/native/vk-bridge/icd/wsi_ahb_swap.* "$ROOT"/native/vk-bridge/icd/ahb_wsi_* | sha256sum | cut -c1-64)

lodos_guest_prepare

# Tools used by the accept/inspection path (file, binutils) — install if missing (idempotent).
guest 'export DEBIAN_FRONTEND=noninteractive; need=""; for p in file binutils; do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done; [ -z "$need" ] || { apt-get update -q && apt-get install -y -q --no-install-recommends $need; }' >/dev/null

# Idempotency: skip the (long) build when the installed lib matches this patch sha.
have=$(guest "cat $PREFIX/PATCH_SHA 2>/dev/null; test -f $PREFIX/lib/libwlroots-0.18.so && echo LIBOK" | tr -d '\r' || true)
if grep -q "^$PATCH_SHA\$" <<<"$have" && grep -q '^LIBOK$' <<<"$have"; then
  echo "T165: up to date (patch $PATCH_SHA), skipping build"
else
  # Source archive at the pinned commit + patch, pushed into the guest /tmp.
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
echo "T165 build_seconds=$((end - start))"
GUEST
  "${ADB[@]}" push "$TMPD/wlroots.tar" "$RFS/tmp/wlroots.tar" >/dev/null
  "${ADB[@]}" push "$TMPD/lodos.patch" "$RFS/tmp/lodos.patch" >/dev/null
  "${ADB[@]}" push "$TMPD/lodos2.patch" "$RFS/tmp/lodos2.patch" >/dev/null
  "${ADB[@]}" push "$TMPD/build.sh" "$RFS/tmp/lodos-wlr-build.sh" >/dev/null
  rm -rf "$TMPD"
  guest "sh /tmp/lodos-wlr-build.sh" | tr -d '\r' | tee build/tablet-wlroots-build.log
  guest "echo $PATCH_SHA > $PREFIX/PATCH_SHA" >/dev/null
fi

# Report: exported wlr_ symbols and the patch marker in the installed library.
WLR_LIB=$PREFIX/lib/libwlroots-0.18.so
EXPORTS=$(guest "nm -D --defined-only $WLR_LIB | grep -c ' T wlr_'" 2>&1 | tr -dc 0-9)
echo "WLR_LIB=$WLR_LIB"
echo "WLR_EXPORTS=${EXPORTS:-0}"
