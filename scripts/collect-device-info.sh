#!/usr/bin/env bash
# Collect privacy-filtered Android device hardware/driver info over adb for tools/device-report.py.
# Usage: scripts/collect-device-info.sh [out-file] (default device-info.txt); honors $ANDROID_SERIAL
# Needs: phone (adb, org.lodos not required)
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Collect privacy-filtered Android device hardware/driver info over adb for tools/device-report.py.
set -euo pipefail
export LC_ALL=C

OUT=${1:-device-info.txt}

ADB_ARGS=()
if [ -n "${ANDROID_SERIAL:-}" ]; then
    ADB_ARGS=(-s "$ANDROID_SERIAL")
fi

adb_sh() {
    adb "${ADB_ARGS[@]}" shell "$@" </dev/null
}

# Privacy filter: drop serial numbers, IMEI/MEID/IMSI/ICCID, Wi-Fi/BT MAC addresses,
# persist.sys.* user state, ril/gsm carrier state, emails, and host account names.
filter_privacy() {
    grep -viE '(\[?(ro\.serialno|ro\.boot\.serialno|ro\.boot\.serial|.*serialno)|imei|meid|imsi|iccid|macaddr|mac_addr|wifi\..*mac|\.mac\b|bssid|\bssid\b|bluetooth\..*addr|bd_addr|persist\.sys\.|gsm\.sim|ril\.|@|/sdcard/|/storage/emulated/)' || true
}

if ! command -v adb >/dev/null 2>&1; then
    echo "error: adb not found in PATH" >&2
    exit 1
fi

{
    echo "=== sdk_and_abi ==="
    for prop in \
        ro.build.version.release \
        ro.build.version.sdk \
        ro.product.cpu.abi \
        ro.product.cpu.abilist \
        ro.product.manufacturer \
        ro.product.model \
        ro.product.device \
        ro.hardware \
        ro.board.platform \
        ro.soc.model \
        ro.soc.manufacturer \
        ro.hardware.egl \
        ro.hardware.vulkan \
        ro.opengles.version; do
        val=$(adb_sh getprop "$prop" 2>/dev/null | tr -d '\r' || true)
        printf '[%s]: [%s]\n' "$prop" "$val"
    done | filter_privacy

    echo "=== uname ==="
    adb_sh uname -a 2>/dev/null | tr -d '\r' | filter_privacy

    echo "=== meminfo ==="
    adb_sh head -n 10 /proc/meminfo 2>/dev/null | tr -d '\r' || true

    echo "=== cpuinfo ==="
    adb_sh cat /proc/cpuinfo 2>/dev/null | tr -d '\r' | grep -iE '^(processor|model name|hardware|cpu architecture|features|vendor_id)' || true

    echo "=== gpu_nodes ==="
    adb_sh 'ls -l /dev/mali0 /dev/kgsl-3d0 /dev/dri 2>&1 || true' | tr -d '\r' | filter_privacy

    echo "=== gpu_props ==="
    adb_sh 'dumpsys SurfaceFlinger 2>/dev/null | grep -iE "GLES:|OpenGL|Vulkan" | head -n 10 || true' | tr -d '\r' | filter_privacy

    echo "=== vulkaninfo ==="
    adb_sh 'cmd gpu vkjson 2>/dev/null | grep -iE "deviceName|driverName|apiVersion|driverVersion|vendorID" | head -n 10 || true' | tr -d '\r' | filter_privacy

    echo "=== storage ==="
    adb_sh 'df -k /data 2>/dev/null || df /data' | tr -d '\r' | filter_privacy

    echo "=== page_size ==="
    adb_sh 'getconf PAGESIZE 2>/dev/null || echo unknown' | tr -d '\r'

    echo "=== getprop ==="
    adb_sh getprop 2>/dev/null | tr -d '\r' | filter_privacy
} > "$OUT"

echo "Wrote redacted device report input to $OUT"
