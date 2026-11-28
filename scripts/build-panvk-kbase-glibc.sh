#!/usr/bin/env bash
# Cross build glibc PanVK (libvulkan_panfrost.so) for the Debian guest on a PC.
# Same flow as scripts/build-turnip-glibc.sh: pinned upstream Mesa source,
# optional LodOS patch series, meson cross build inside the PC trixie rootfs.
#
# Kbase (/dev/mali0) backend: NOT yet present. Upstream Mesa 5a07217 has no
# kbase pan_kmod backend (grep: no "/dev/mali" in src/panfrost/lib/kmod).
# Drop the kbase patch series into patches/panvk-kbase/*.patch to add it; the
# script applies every *.patch there in sorted order and fails on drift.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC="$ROOT/third_party/src/panvk-kbase"
BUILD="$ROOT/build/panvk-kbase-glibc"
RFS="$ROOT/build/pc-rootfs"
PROOT="$ROOT/build/proot/x86_64/proot"
STATE="$ROOT/build/pc-panvk-kbase-glibc"
REPO=https://gitlab.freedesktop.org/mesa/mesa.git
COMMIT=5a07217f034b3e50d8c7c7794f97a2df1742613b
CROSS="$ROOT/scripts/cross/aarch64-linux-gnu.ini"
PATCH_DIR="$ROOT/patches/panvk-kbase"

if [ ! -d "$SRC/.git" ]; then
    mkdir -p "$SRC"
    git -C "$SRC" init -q
    git -C "$SRC" remote add origin "$REPO"
fi
if [ "$(git -C "$SRC" rev-parse -q --verify HEAD 2>/dev/null || true)" != "$COMMIT" ]; then
    git -C "$SRC" fetch -q --depth 1 origin "$COMMIT"
    git -C "$SRC" checkout -q -f FETCH_HEAD
fi
actual=$(git -C "$SRC" rev-parse HEAD)
[ "$actual" = "$COMMIT" ] || { echo "Mesa source mismatch: $actual (expected $COMMIT)" >&2; exit 1; }

# Apply the LodOS/kbase patch series (none yet). Reverse-check first so reruns are idempotent.
shopt -s nullglob
for p in "$PATCH_DIR"/*.patch; do
    if git -C "$SRC" apply --reverse --check "$p" >/dev/null 2>&1; then
        continue
    fi
    git -C "$SRC" apply --check "$p"
    git -C "$SRC" apply "$p"
    echo "applied $(basename "$p")"
done
shopt -u nullglob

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
          libdrm-dev:arm64 libexpat1-dev:arm64 zlib1g-dev:arm64 libzstd-dev:arm64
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
        src=$root/third_party/src/panvk-kbase
        out=$root/build/panvk-kbase-clc-native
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

# Platforms are empty (no Wayland/X11 target dev packages in this rootfs yet); PanVK
# still builds the Vulkan ICD. Zink/GL are not built: the T171 target needs only Vulkan.
PROOT_TMP_DIR="$STATE/tmp" "$PROOT" -0 -r "$RFS" --link2symlink --sysvipc \
    -b /dev -b /proc -b /sys -b "$STATE/shm:/dev/shm" -b "$ROOT:$ROOT" -w /root \
    /usr/bin/env ROOT="$ROOT" CLC_DIRS="$CLC_BUILD/src/compiler/clc:$CLC_BUILD/src/compiler/spirv:$CLC_BUILD/src/panfrost/clc" /bin/bash -ec '
        root=$ROOT
        src=$root/third_party/src/panvk-kbase
        out=$root/build/panvk-kbase-glibc
        cross=$root/scripts/cross/aarch64-linux-gnu.ini
        export PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig
        export PKG_CONFIG_SYSROOT_DIR=/
        export PATH="$CLC_DIRS:/usr/local/bin:/usr/bin:/bin"
        opts="--prefix=/usr --libdir=lib/aarch64-linux-gnu/lodos --buildtype=release
            -Dvulkan-drivers=panfrost -Dgallium-drivers= -Dplatforms=
            -Dmesa-clc=system -Dprecomp-compiler=system -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dllvm=disabled
            -Dopengl=false -Dbuild-tests=false -Dvalgrind=disabled -Dlmsensors=disabled
            -Dlibunwind=disabled -Dexpat=enabled -Dzstd=enabled"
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
if ! strings "$BUILD/libvulkan_panfrost.so" | grep -q '/dev/mali'; then
    echo "WARNING: kbase (/dev/mali0) backend not compiled in; patches/panvk-kbase/ is empty or incomplete" >&2
fi
printf 'PanVK glibc aarch64 build: %s (%s bytes)\n' "$BUILD/libvulkan_panfrost.so" "$(stat -c %s "$BUILD/libvulkan_panfrost.so")"
