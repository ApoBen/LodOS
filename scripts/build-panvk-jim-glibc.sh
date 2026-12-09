#!/usr/bin/env bash
# Cross build glibc PanVK (libvulkan_panfrost.so) for the Debian guest from JimVulkan/mali-panvk.
# Usage: scripts/build-panvk-jim-glibc.sh (no args); LODOS_NATIVE=1 forces native arm64 build.
# Needs: pc (proot rootfs, net, cross gcc)
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Cross build glibc PanVK (libvulkan_panfrost.so) for the Debian guest on a PC, from the
# JimVulkan/mali-panvk tree directly (T184). That tree is a full Mesa 27.0.0-devel tree whose
# kbase backend (src/panfrost/lib/kmod/kbase_kmod.c, SPDX MIT) is always compiled in: no
# meson option is needed, /dev/mali0 is probed at runtime. MIT, covers Mali-G720 / CSF (arch 12).
# Pinned upstream commit below; see docs/research/kbase-license.md and THIRD_PARTY.md.
#
# Same flow as scripts/build-panvk-kbase-glibc.sh (which builds the older Mesa 26.3 base with the
# zenithblue series, LOCAL-ONLY). Optional LodOS glue patches: patches/mali-panvk/*.patch, applied
# last onto the pinned upstream tree. The upstream tree itself is never edited by hand.
#
# Outputs: build/panvk-jim-glibc/{libvulkan_panfrost.so,panfrost_icd.aarch64.json}
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC="$ROOT/third_party/src/mali-panvk"
BUILD="$ROOT/build/panvk-jim-glibc"
RFS="$ROOT/build/pc-rootfs"
PROOT="$ROOT/build/proot/x86_64/proot"
STATE="$ROOT/build/pc-panvk-jim-glibc"
REPO=https://github.com/JimVulkan/mali-panvk.git
COMMIT=58f2c55854bd48b18df756edb11f187af9cd2fde
CROSS="$ROOT/scripts/cross/aarch64-linux-gnu.ini"
NATIVE=0
# Native build on an arm64 host (CI arm runner) or when forced: plain host toolchain, no rootfs/proot.
if [ "$(uname -m)" = aarch64 ] || [ "${LODOS_NATIVE:-0}" = 1 ]; then NATIVE=1; fi
PATCH_DIR="$ROOT/patches/mali-panvk"

# Clone (if needed) and check out an exact commit; verify HEAD.
fetch_pinned() { # dir repo commit
    local dir=$1 repo=$2 commit=$3 actual
    if [ ! -d "$dir/.git" ]; then
        mkdir -p "$dir"
        git -C "$dir" init -q
        git -C "$dir" remote add origin "$repo"
    fi
    if [ "$(git -C "$dir" rev-parse -q --verify HEAD 2>/dev/null || true)" != "$commit" ]; then
        git -C "$dir" fetch -q --depth 1 origin "$commit"
        git -C "$dir" checkout -q -f FETCH_HEAD
    fi
    actual=$(git -C "$dir" rev-parse HEAD)
    [ "$actual" = "$commit" ] || { echo "source mismatch in $dir: $actual (expected $commit)" >&2; exit 1; }
}

fetch_pinned "$SRC" "$REPO" "$COMMIT"

# Identity of the source tree (pinned commit + LodOS patches); a change re-prepares the tree.
series_id() {
    shopt -s nullglob
    {
        echo "$COMMIT"
        for p in "$PATCH_DIR"/*.patch; do sha256sum "$p"; done
    } | sha256sum | cut -d' ' -f1
    shopt -u nullglob
}

want_id=$(series_id)
if [ "$(cat "$SRC/.lodos-series-id" 2>/dev/null || true)" != "$want_id" ]; then
    git -C "$SRC" reset -q --hard "$COMMIT"
    git -C "$SRC" clean -fdxq
    shopt -s nullglob
    for p in "$PATCH_DIR"/*.patch; do
        git -C "$SRC" apply "$p" 2>/dev/null || git -C "$SRC" apply --recount "$p" \
            || { echo "PATCH-DRIFT: $p does not apply" >&2; exit 1; }
        echo "applied lodos $(basename "$p")"
    done
    shopt -u nullglob
    echo "$want_id" > "$SRC/.lodos-series-id"
else
    echo "Mesa tree already prepared ($want_id)"
fi

if [ "$NATIVE" = 1 ]; then
    # CLC compilers (mesa_clc, vtn_bindgen2, panfrost_compile) are built by this same meson tree.
    export PATH="/usr/lib/llvm-19/bin:$PATH"
    out="$ROOT/build/panvk-jim-glibc-meson"
    opts="--prefix=/usr --libdir=lib/aarch64-linux-gnu/lodos --buildtype=release
        -Dvulkan-drivers=panfrost -Dgallium-drivers= -Dplatforms=wayland -Dglx=disabled -Degl=disabled
        -Dgbm=disabled -Dllvm=enabled -Dmesa-clc=enabled -Dprecomp-compiler=enabled -Dspirv-tools=enabled
        -Dopengl=false -Dbuild-tests=false -Dvalgrind=disabled -Dlmsensors=disabled
        -Dlibunwind=disabled -Dexpat=enabled -Dzstd=enabled"
    if [ ! -f "$out/build.ninja" ]; then
        meson setup "$out" "$SRC" $opts
    else
        meson setup --reconfigure "$out" "$SRC" $opts
    fi
    ninja -C "$out" src/panfrost/vulkan/libvulkan_panfrost.so
else
    [ -x "$RFS/bin/sh" ] || { echo "PC rootfs missing; run scripts/pc-guest.sh setup first" >&2; exit 1; }
    [ -x "$PROOT" ] || bash "$ROOT/scripts/build-proot-pc.sh"
    mkdir -p "$BUILD" "$STATE/tmp" "$STATE/shm"
    chmod 1777 "$STATE/shm"

    # Debian's multiarch packages provide target headers/libraries and the GCC cross toolchain.
    PROOT_TMP_DIR="$STATE/tmp" "$PROOT" -0 -r "$RFS" --link2symlink --sysvipc \
        -b /dev -b /proc -b /sys -b "$STATE/shm:/dev/shm" -b "$ROOT:$ROOT" -w /root \
        /usr/bin/env DEBIAN_FRONTEND=noninteractive /bin/bash -ec '
            dpkg --add-architecture arm64
            apt-get update -q
            apt-get install -y -q --no-install-recommends \
              crossbuild-essential-arm64 pkg-config meson ninja-build python3-mako python3-yaml \
              libdrm-dev:arm64 libexpat1-dev:arm64 zlib1g-dev:arm64 libzstd-dev:arm64 \
              libwayland-dev:arm64 libwayland-bin wayland-protocols
            apt-get clean
        '

    # PanVK's CLC shaders need mesa_clc/vtn_bindgen2 built for the BUILD machine (x86_64), from the
    # SAME tree (Mesa 27 compiler sources). Built natively once; the cross build uses them via
    # -Dmesa-clc=system. panfrost_compile is built natively too, for -Dprecomp-compiler=system.
    CLC_BUILD="$ROOT/build/panvk-jim-clc-native"
    CLC_BIN="$CLC_BUILD/src/compiler/clc/mesa_clc"
    VTN_BIN="$CLC_BUILD/src/compiler/spirv/vtn_bindgen2"
    PANC_BIN="$CLC_BUILD/src/panfrost/clc/panfrost_compile"
    if [ ! -x "$CLC_BIN" ] || [ ! -x "$VTN_BIN" ] || [ ! -x "$PANC_BIN" ]; then
    PROOT_TMP_DIR="$STATE/tmp" "$PROOT" -0 -r "$RFS" --link2symlink --sysvipc \
        -b /dev -b /proc -b /sys -b "$STATE/shm:/dev/shm" -b "$ROOT:$ROOT" -w /root \
        /usr/bin/env ROOT="$ROOT" DEBIAN_FRONTEND=noninteractive PATH=/usr/lib/llvm-19/bin:/usr/local/bin:/usr/bin:/bin /bin/bash -ec '
            apt-get install -y -q --no-install-recommends llvm-19-dev libclang-cpp-dev \
              libclang-common-19-dev libclang-19-dev libllvmspirvlib-19-dev bison flex ninja-build
            apt-get clean
            root=$ROOT
            src=$root/third_party/src/mali-panvk
            out=$root/build/panvk-jim-clc-native
            if [ ! -f "$out/build.ninja" ]; then
              meson setup "$out" "$src" --buildtype=release \
                -Dvulkan-drivers=panfrost  -Dgallium-drivers= -Dplatforms= -Dglx=disabled -Degl=disabled \
                -Dgbm=disabled -Dopengl=false -Dbuild-tests=false -Dvalgrind=disabled \
                -Dlmsensors=disabled -Dlibunwind=disabled -Dllvm=enabled -Dmesa-clc=enabled -Dprecomp-compiler=enabled \
                -Dinstall-mesa-clc=true -Dspirv-tools=enabled
            fi
            ninja -C "$out" src/compiler/clc/mesa_clc src/compiler/spirv/vtn_bindgen2 src/panfrost/clc/panfrost_compile
        '
    fi

    # Enable Wayland WSI platform so PanVK exports VK_KHR_wayland_surface (needed by zink kopper).
    # Zink/GL are not built: the target needs only the Vulkan ICD.
    PROOT_TMP_DIR="$STATE/tmp" "$PROOT" -0 -r "$RFS" --link2symlink --sysvipc \
        -b /dev -b /proc -b /sys -b "$STATE/shm:/dev/shm" -b "$ROOT:$ROOT" -w /root \
        /usr/bin/env ROOT="$ROOT" CLC_DIRS="$CLC_BUILD/src/compiler/clc:$CLC_BUILD/src/compiler/spirv:$CLC_BUILD/src/panfrost/clc" /bin/bash -ec '
            root=$ROOT
            src=$root/third_party/src/mali-panvk
            out=$root/build/panvk-jim-glibc-meson
            cross=$root/scripts/cross/aarch64-linux-gnu.ini
            export PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig
            export PKG_CONFIG_SYSROOT_DIR=/
            export PATH="$CLC_DIRS:/usr/local/bin:/usr/bin:/bin"
            opts="--prefix=/usr --libdir=lib/aarch64-linux-gnu/lodos --buildtype=release
                -Dvulkan-drivers=panfrost -Dgallium-drivers= -Dplatforms=wayland
                -Dmesa-clc=system -Dprecomp-compiler=system -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dllvm=disabled
                -Dopengl=false -Dbuild-tests=false -Dvalgrind=disabled -Dlmsensors=disabled
                -Dlibunwind=disabled -Dexpat=enabled -Dzstd=enabled"
            if [ ! -f "$out/build.ninja" ]; then
              meson setup "$out" "$src" --cross-file "$cross" $opts
            else
              meson setup --reconfigure "$out" "$src" --cross-file "$cross" $opts
            fi
            ninja -C "$out" src/panfrost/vulkan/libvulkan_panfrost.so
        '

fi

LIB="$ROOT/build/panvk-jim-glibc-meson/src/panfrost/vulkan/libvulkan_panfrost.so"
[ -s "$LIB" ] || { echo "PanVK library not produced: $LIB" >&2; exit 1; }
cp -f "$LIB" "$BUILD/libvulkan_panfrost.so"
cat > "$BUILD/panfrost_icd.aarch64.json" <<'JSON'
{
  "file_format_version": "1.0.0",
  "ICD": {
    "library_path": "/usr/lib/aarch64-linux-gnu/lodos/libvulkan_panfrost.so",
    "api_version": "1.4.0"
  }
}
JSON
# Capture first: with pipefail, `strings | grep -q` reports SIGPIPE as failure.
S=$(strings "$BUILD/libvulkan_panfrost.so")
if ! grep -q '/dev/mali' <<<"$S"; then
    echo "kbase (/dev/mali) backend NOT found in the build" >&2
    exit 1
fi
printf 'PanVK jim glibc aarch64 build: %s (%s bytes)\n' "$BUILD/libvulkan_panfrost.so" "$(stat -c %s "$BUILD/libvulkan_panfrost.so")"
