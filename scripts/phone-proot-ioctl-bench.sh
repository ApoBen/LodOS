#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Benchmark proot before/after Android handled-ioctl filter on phone
# Usage: ./phone-proot-ioctl-bench.sh (compares libproot-old.so vs libproot.so via proot-bench)
# Needs: phone, adb, ADB_SERIAL environment, rootfs at /data/local/tmp/lodos/rootfs/debian, ANDROID_NDK
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Benchmark proot before/after Android handled-ioctl filter on phone
# Usage: ./phone-proot-ioctl-bench.sh (compares libproot-old.so vs libproot.so via proot-bench)
# Needs: phone, adb, ADB_SERIAL environment, rootfs at /data/local/tmp/lodos/rootfs/debian, ANDROID_NDK

# Build both variants from the same pinned source. The old build omits only patches/proot/*.patch.
PROOT_NO_PATCH=1 bash scripts/build-proot.sh >/dev/null
cp build/proot/arm64/libproot.so "$TMP/libproot-old.so"
bash scripts/build-proot.sh >/dev/null
"${ADB[@]}" shell "test -x $RFS/bin/sh" || { echo "phone Debian rootfs missing at $RFS; prepare it with scripts/phone-guest-panvk.sh" >&2; exit 1; }

CC="$ANDROID_NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android29-clang"
"$CC" -O2 -static -o "$TMP/bench" tools/proot-bench/bench.c
"${ADB[@]}" shell "mkdir -p $PD $L/tmp"
"${ADB[@]}" push "$TMP/libproot-old.so" "$PD/libproot-old.so" >/dev/null
"${ADB[@]}" push build/proot/arm64/libproot.so "$PD/libproot-new.so" >/dev/null
"${ADB[@]}" push build/proot/arm64/libproot-loader.so "$PD/libproot-loader.so" >/dev/null
"${ADB[@]}" push "$TMP/bench" "$L/bench" >/dev/null
"${ADB[@]}" shell "chmod 755 $PD/libproot-old.so $PD/libproot-new.so $PD/libproot-loader.so $L/bench"

"${ADB[@]}" shell "$L/bench --ioctl-only --runner native" | tr -d '\r'
run_proot() {
  local tag=$1 lib=$2
  "${ADB[@]}" shell "cd $L && PROOT_LOADER=$PD/libproot-loader.so PROOT_TMP_DIR=$L/tmp \\
    $PD/$lib -0 -r $RFS --link2symlink --sysvipc --kill-on-exit \\
    -b /dev -b /proc -b /sys -b $L/bench:/tmp/bench -w /root \\
    /tmp/bench --ioctl-only --runner $tag" | tr -d '\r'
}
run_proot proot-old libproot-old.so
run_proot proot-new libproot-new.so

# The rootfs and PanVK stack exist, but this benchmark runs without the T202 phoc/Wayland session
# needed by the off-screen GL client. Keep the GPU result explicit and machine-readable.
echo 'GPU_FPS=skip reason=no active phone Wayland session for glmark2'
