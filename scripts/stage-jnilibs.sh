#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T017/T022/D4: stage native libs and executables into APK jniLibs as lib*.so.
# Usage: scripts/stage-jnilibs.sh (no args; builds rust/C/aarch64 artifacts and copies them into android/app/src/main/jniLibs)
# Needs: pc (cargo-ndk, clang)
set -euo pipefail
cd "$(dirname "$0")/.."
D=android/app/src/main/jniLibs/arm64-v8a
# Build the in-process Android rootfs extractor with its JNI exports enabled.
bash scripts/build-rs.sh native/lodos-rootfs --features jni
bash scripts/build-rs.sh native/lodos-wl
bash scripts/build-rs.sh native/lodos-audio --features android
bash scripts/build-rs.sh android/winlator/src/main/cpp/gn-download/rust
bash scripts/build-audio-relay.sh
bash scripts/build-lodos-ime.sh aarch64
bash scripts/build-init.sh aarch64
ARCH=aarch64 bash scripts/build-tawcroot.sh >/dev/null
mkdir -p build/elogind-shim
clang --target=aarch64-linux-gnu -O2 -Wall -fPIC -shared -nostdlib -fno-builtin -fuse-ld=lld \
  -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384 \
  -o build/elogind-shim/libelogind_shim.so native/elogind-shim/elogind_shim.c
declare -A M=(
  [build/proot/arm64/libproot.so]=libproot.so
  [build/proot/arm64/libproot-loader.so]=libproot_loader.so
  [build/rs/arm64/liblodos_wl.so]=liblodos_wl.so
  [build/rs/arm64/lodos-wl]=liblodos_wl_bin.so
  [build/lodos-wl/arm64/shm_fill]=libshmfill.so
  [build/rs/arm64/liblodos_rootfs.so]=liblodos_rootfs.so
  [build/rs/arm64/libgndownload.so]=libgndownload.so
  [build/rs/arm64/lodos-audio]=liblodos_audio.so
  [build/rs/arm64/liblodos_audio.so]=liblodos_audio_jni.so
  [build/audio-relay/aarch64/lodos-audio-relay]=liblodos_audio_relay.so
  [build/lodos-ime/aarch64/lodos-ime]=liblodos_ime.so
  [build/init/aarch64/lodos-init]=liblodos_init.so
  [build/init/aarch64/systemctl]=liblodos_systemctl.so
  [build/tawcroot/aarch64/tawcroot]=libtawcroot.so
  [build/elogind-shim/libelogind_shim.so]=liblodos_elogind_shim.so
)
for s in "${!M[@]}"; do [ -f "$s" ] || { echo "missing $s (build it first)" >&2; exit 1; }; done
mkdir -p "$D"
for s in "${!M[@]}"; do install -m 755 "$s" "$D/${M[$s]}"; done
ls -l "$D"
