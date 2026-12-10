#!/usr/bin/env bash
# Cross build glibc PanVK (libvulkan_panfrost.so, kbase backend) for the Debian guest on a PC.
# Usage: scripts/build-panvk-kbase-glibc.sh (no args); LODOS_KBASE_SRC=zenithblue|none.
# Needs: pc (proot rootfs, net, cross gcc)
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Cross build glibc PanVK (libvulkan_panfrost.so) for the Debian guest on a PC.
# Same flow as scripts/build-turnip-glibc.sh: pinned upstream Mesa source,
# optional LodOS patch series, meson cross build inside the PC trixie rootfs.
#
# Kbase (/dev/mali0) backend. Default LODOS_KBASE_SRC=zenithblue: the kbase series of
# zenithblue-oss/panvk-kbase-android (pinned; same Mesa base 5a07217) is applied onto the
# pinned Mesa tree at build time. That source is NOT tracked by LodOS and NOT copied into
# patches/ or any tracked path. LOCAL-ONLY until the license is cleared (ai.md D31).
# LODOS_KBASE_SRC=none builds plain Mesa + patches/panvk-kbase/*.patch only.
# Our own glue patches (glibc/cross, see patches/panvk-kbase/README.md) are applied last.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC="$ROOT/third_party/src/panvk-kbase"
WORK="$ROOT/build/panvk-kbase-src/src"
BUILD="$ROOT/build/panvk-kbase-glibc"
RFS="$ROOT/build/pc-rootfs"
PROOT="$ROOT/build/proot/x86_64/proot"
STATE="$ROOT/build/pc-panvk-kbase-glibc"
REPO=https://gitlab.freedesktop.org/mesa/mesa.git
COMMIT=5a07217f034b3e50d8c7c7794f97a2df1742613b
PATCH_DIR="$ROOT/patches/panvk-kbase"

KBASE_SRC=${LODOS_KBASE_SRC:-zenithblue}
ZB_REPO=https://github.com/zenithblue-oss/panvk-kbase-android
ZB_COMMIT=cf70e02b918e1864cbcd746a7fefa57b96c673ce
ZB_SRC="$ROOT/third_party/src/panvk-kbase-android"
# Series order = scripts/apply-patches.sh order for a CSF target. Skipped on purpose:
# android/ (bionic AHB/gralloc), wsi/ (Android swapchain), csf-v11 (G615 quirks; the
# pinned tree has no csf-v12 family yet, and the target is G720 = arch 12).
# Single exception from csf-v11: 038-crc-init-kmod-munmap.patch (generic kbase SAME_VA
# fix so CRC-init unmap uses pan_kmod_bo_munmap instead of raw os_munmap, T352).
# csf-v11/075 kmod hunks add kbase_kmod_csf_export_cqs64_fence() (T389 async WSI fences;
# Mesa hunks live in patches/panvk-kbase/0008-* because 0006/0007 sit ahead of them).
ZB_SERIES=""
ZB_EXTRA=""
ZB_KMOD_EXTRA=""
MESON_KMDS=()
case "$KBASE_SRC" in
    zenithblue)
        ZB_SERIES="common kbase-common app-loader csf"
        ZB_EXTRA="csf-v11/038-crc-init-kmod-munmap.patch"
        ZB_KMOD_EXTRA="csf-v11/075-export-kbase-sync-file-fences-through-a-kcpu-queue.patch"
        # shellcheck disable=SC2054  # comma is part of the meson option value, not an element separator
        MESON_KMDS=(-Dpanfrost-kmds=panfrost,panthor,kbase)
        ;;
    none) ;;
    *) echo "LODOS_KBASE_SRC must be zenithblue or none (got $KBASE_SRC)" >&2; exit 1 ;;
esac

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

if [ "$KBASE_SRC" = zenithblue ]; then
    fetch_pinned "$ZB_SRC" "$ZB_REPO" "$ZB_COMMIT"
    # The kbase series is only valid on the Mesa commit it was made for.
    zb_mesa=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['mesaCommit'])" "$ZB_SRC/sources.lock")
    [ "$zb_mesa" = "$COMMIT" ] || { echo "zenithblue pins Mesa $zb_mesa, LodOS pins $COMMIT" >&2; exit 1; }
fi

# Identity of everything that goes into the Mesa tree; a change re-prepares the tree.
series_id() {
    shopt -s nullglob
    {
        echo "$COMMIT $KBASE_SRC $ZB_COMMIT"
        for fam in $ZB_SERIES; do
            for p in "$ZB_SRC/patches/$fam"/*.patch; do sha256sum "$p"; done
            if [ -d "$ZB_SRC/patches/$fam/files" ]; then
                (cd "$ZB_SRC/patches/$fam/files" && find . -type f ! -name README -exec sha256sum {} + | sort)
            fi
        done
        for rel in $ZB_EXTRA $ZB_KMOD_EXTRA; do
            sha256sum "$ZB_SRC/patches/$rel"
        done
        for p in "$PATCH_DIR"/*.patch; do sha256sum "$p"; done
    } | sha256sum | cut -d' ' -f1
    shopt -u nullglob
}

apply_one() { # repo patch
    git -C "$1" apply "$2" 2>/dev/null || git -C "$1" apply --recount "$2" || { echo "PATCH-DRIFT: $2 does not apply" >&2; exit 1; }
}

# Keep the upstream Mesa clone clean and stage the patched source tree under build/.
if [ -f "$SRC/.lodos-series-id" ]; then
    git -C "$SRC" reset -q --hard "$COMMIT"
    git -C "$SRC" clean -fdxq
fi
if [ ! -e "$WORK/.git" ]; then
    rm -rf "$WORK"
    mkdir -p "$(dirname "$WORK")"
    git -C "$SRC" worktree prune
    git -C "$SRC" worktree add -q -f --detach "$WORK" "$COMMIT"
fi

# Rebuild the Mesa worktree (pinned commit + series) when series identity or script changes.
want_id=$(series_id)
if [ "$(cat "$WORK/.lodos-series-id" 2>/dev/null || true)" != "$want_id" ] || [ "$0" -nt "$WORK/.lodos-series-id" ]; then
    git -C "$WORK" checkout -q -f --detach "$COMMIT"
    git -C "$WORK" reset -q --hard "$COMMIT"
    git -C "$WORK" clean -fdxq
    shopt -s nullglob
    for fam in $ZB_SERIES; do
        for p in "$ZB_SRC/patches/$fam"/*.patch; do
            apply_one "$WORK" "$p"
            echo "applied [$fam] $(basename "$p")"
        done
        if [ -d "$ZB_SRC/patches/$fam/files" ]; then
            (cd "$ZB_SRC/patches/$fam/files" && find . -type f ! -name README -print0 | tar --null -cf - -T -) | (cd "$WORK" && tar -xf -)
            echo "copied [$fam] files/"
        fi
    done
    for rel in $ZB_EXTRA; do
        apply_one "$WORK" "$ZB_SRC/patches/$rel"
        echo "applied [extra] $rel"
    done
    for rel in $ZB_KMOD_EXTRA; do
        git -C "$WORK" apply --include="src/panfrost/lib/kmod/*" "$ZB_SRC/patches/$rel" || \
            git -C "$WORK" apply --recount --include="src/panfrost/lib/kmod/*" "$ZB_SRC/patches/$rel" || \
            { echo "PATCH-DRIFT: $rel (kmod)" >&2; exit 1; }
        echo "applied [kmod-extra] $rel"
    done
    for p in "$PATCH_DIR"/*.patch; do
        apply_one "$WORK" "$p"
        echo "applied lodos $(basename "$p")"
    done
    shopt -u nullglob
    echo "$want_id" > "$WORK/.lodos-series-id"
else
    echo "Mesa tree already prepared (series $want_id)"
    for p in "$PATCH_DIR"/*.patch; do
        [ -e "$p" ] || continue
        echo "lodos patch configured $(basename "$p")"
    done
fi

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

# PanVK's CLC shaders need mesa_clc/vtn_bindgen2 built for the BUILD machine (x86_64).
# Build them natively once (LLVM 19 + SPIRV-LLVM-Translator from the rootfs), then the
# cross build uses them via -Dmesa-clc=system. panfrost_compile (the Panfrost NIR compiler
# that generates libpan shaders) is built natively too, for -Dprecomp-compiler=system.
# The cross build itself does not link LLVM.
CLC_BUILD="$ROOT/build/panvk-kbase-clc-native"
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
        src=$root/build/panvk-kbase-src/src
        out=$root/build/panvk-kbase-clc-native
        if [ -f "$out/meson-info/meson-info.json" ] && ! grep -Fq "\"source\": \"$src\"" "$out/meson-info/meson-info.json"; then
          rm -rf "$out"
        fi
        if [ ! -f "$out/build.ninja" ]; then
          meson setup "$out" "$src" --buildtype=release \
            -Dvulkan-drivers= -Dgallium-drivers= -Dplatforms= -Dglx=disabled -Degl=disabled \
            -Dgbm=disabled -Dopengl=false -Dbuild-tests=false -Dvalgrind=disabled \
            -Dlmsensors=disabled -Dlibunwind=disabled -Dllvm=enabled -Dmesa-clc=enabled \
            -Dinstall-mesa-clc=true -Dspirv-tools=enabled -Dtools=panfrost
        fi
        ninja -C "$out" src/compiler/clc/mesa_clc src/compiler/spirv/vtn_bindgen2 src/panfrost/clc/panfrost_compile
    '
fi

# Enable Wayland WSI platform so PanVK exports VK_KHR_wayland_surface (needed by zink kopper).
# Zink/GL are not built: the target needs only the Vulkan ICD.
PROOT_TMP_DIR="$STATE/tmp" "$PROOT" -0 -r "$RFS" --link2symlink --sysvipc \
    -b /dev -b /proc -b /sys -b "$STATE/shm:/dev/shm" -b "$ROOT:$ROOT" -w /root \
    /usr/bin/env ROOT="$ROOT" CLC_DIRS="$CLC_BUILD/src/compiler/clc:$CLC_BUILD/src/compiler/spirv:$CLC_BUILD/src/panfrost/clc" KMDS_OPT="${MESON_KMDS[*]:-}" /bin/bash -ec '
        root=$ROOT
        src=$root/build/panvk-kbase-src/src
        out=$root/build/panvk-kbase-glibc
        cross=$root/scripts/cross/aarch64-linux-gnu.ini
        export PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig
        export PKG_CONFIG_SYSROOT_DIR=/
        export PATH="$CLC_DIRS:/usr/local/bin:/usr/bin:/bin"
        opts="--prefix=/usr --libdir=lib/aarch64-linux-gnu/lodos --buildtype=release
            -Dvulkan-drivers=panfrost -Dgallium-drivers= -Dplatforms=wayland
            -Dmesa-clc=system -Dprecomp-compiler=system -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dllvm=disabled
            -Dopengl=false -Dbuild-tests=false -Dvalgrind=disabled -Dlmsensors=disabled
            -Dlibunwind=disabled -Dexpat=enabled -Dzstd=enabled $KMDS_OPT"
        if [ -f "$out/meson-info/meson-info.json" ] && ! grep -Fq "\"source\": \"$src\"" "$out/meson-info/meson-info.json"; then
          rm -rf "$out"
          mkdir -p "$out"
        fi
        if [ ! -f "$out/build.ninja" ]; then
          meson setup "$out" "$src" --cross-file "$cross" $opts
        else
          meson setup --reconfigure "$out" "$src" --cross-file "$cross" $opts
        fi
        ninja -C "$out"
    '

LIB=$(find "$BUILD/src" -type f -name libvulkan_panfrost.so -print -quit)
[ -n "$LIB" ] && [ -s "$LIB" ] || { echo "PanVK library not produced under $BUILD" >&2; exit 1; }
[ "$LIB" -ef "$BUILD/libvulkan_panfrost.so" ] || cp -f "$LIB" "$BUILD/libvulkan_panfrost.so"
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
    if [ "$KBASE_SRC" = zenithblue ]; then
        echo "kbase (/dev/mali0) backend NOT compiled in (zenithblue series applied: $want_id)" >&2
        exit 1
    fi
    echo "WARNING: kbase (/dev/mali0) backend not compiled in (LODOS_KBASE_SRC=none)" >&2
fi
printf 'PanVK glibc aarch64 build: %s (%s bytes)\n' "$BUILD/libvulkan_panfrost.so" "$(stat -c %s "$BUILD/libvulkan_panfrost.so")"
