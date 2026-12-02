#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T371: MangoHud overlay on PanVK with screenshot (FPS, GPU/CPU/RAM/temps, device info)

set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
source orch/env.sh

L=/data/local/tmp/lodos/panvk
RFS=$L/rootfs/debian
MANGOHUD_TMP=$(mktemp -d)
trap 'rm -rf "$MANGOHUD_TMP"' EXIT

adbd() {
  adb -s "$ANDROID_SERIAL" "$@"
}

if [ "${DRY_RUN:-0}" != 1 ]; then
  [ -n "${ANDROID_SERIAL:-}" ] || { echo "ANDROID_SERIAL required" >&2; exit 1; }
fi

# Setup guest environment (proot + Debian + PanVK)
GUEST_PANVK=/opt/lodos-gpu/panvk
ICD_NAME=panfrost_icd.aarch64.json
ICD_GUEST=$GUEST_PANVK/$ICD_NAME

guest() {
  local cmd=$1 q
  q=$(printf '%s' "$cmd" | sed "s/'/'\\\\''/g")
  adbd shell "cd $L && PROOT_NO_SECCOMP=1 PROOT_LOADER=$L/proot/libproot-loader.so PROOT_TMP_DIR=$L/tmp \
    $L/proot/libproot.so -0 -r $RFS --link2symlink --sysvipc --kill-on-exit \
    -b /dev -b $L/shm:/dev/shm -b /proc -b /sys -b /dev/mali0 -w /root \
    /usr/bin/env -i HOME=/root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin TERM=xterm \
    /bin/sh -c '$q'"
}

# Install prerequisites in guest
echo "== Guest: installing prerequisites (mangohud, vulkan-tools, libvulkan1, etc)"
guest 'export DEBIAN_FRONTEND=noninteractive; need=""; for p in gcc libc6-dev libvulkan1 vulkan-tools libwayland-client0 libegl-dev libgles-dev libegl-mesa0 libgl1-mesa-dri wget build-essential git; do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done; [ -z "$need" ] || { apt-get update -q >/dev/null 2>&1; apt-get install -y -q --no-install-recommends $need; }'

# Install Mangohud (build from source)
echo "== Guest: building Mangohud from source"
cat > "$MANGOHUD_TMP/install_mangohud.sh" <<'EOS'
#!/bin/sh
set -e
cd /tmp
apt-get update >/dev/null 2>&1
apt-get install -y -q --no-install-recommends \
  libvulkan-dev libgl1-mesa-dev libglvnd-dev \
  libx11-dev libxcb-randr0-dev libxcb-xinerama0-dev \
  libxrender-dev libfontconfig1-dev meson ninja-build
git clone --depth 1 --branch v0.7.2 https://github.com/flightlessmango/MangoHud.git
cd MangoHud
mkdir -p /tmp/mangohud-build && cd /tmp/mangohud-build
meson setup ..
ninja
DESTDIR=/tmp/mangohud-install ninja install
ldconfig
EOS
adbd push "$MANGOHUD_TMP/install_mangohud.sh" "$RFS/tmp/install_mangohud.sh" >/dev/null
adbd shell "chmod 755 $RFS/tmp/install_mangohud.sh"
guest "/tmp/install_mangohud.sh"
echo "MANGOHUD installed"

# Get Vulkan device name and actual readable sysfs metrics. Keep unavailable values blank.
echo "== Getting Vulkan device info"
VK_ENV="VK_ICD_FILENAMES=$ICD_GUEST"
RENDERER=$(guest "$VK_ENV vulkaninfo --summary 2>/dev/null" | grep 'deviceName' | head -1 | sed 's/.*: //' || echo "unknown")
echo "RENDERER=$RENDERER"

# Check available GPU metrics
echo "== Checking available GPU metrics"
GPU_STATS=$(guest 'for f in /sys/class/misc/mali0/device/utilization /sys/kernel/gpu/utilization /sys/class/devfreq/*gpu*/load; do [ -r "$f" ] && cat "$f" && exit; done' 2>/dev/null | tail -1)
THERMAL=$(guest 'for f in /sys/class/thermal/thermal_zone*/temp; do [ -r "$f" ] && printf "%s %s\n" "$f" "$(cat "$f")"; done' 2>/dev/null)
GPU_TEMP=$(printf '%s\n' "$THERMAL" | awk 'tolower($1) ~ /gpu|mali/ {v=$2} END {if(v!="") printf "%.0f",v/1000}')
CPU_TEMP=$(printf '%s\n' "$THERMAL" | awk 'tolower($1) ~ /cpu|soc/ {v=$2} END {if(v!="") printf "%.0f",v/1000}')
CPU_LOAD=$(guest "awk '/^cpu / {total=\$2+\$3+\$4+\$5+\$6+\$7+\$8; idle=\$5+\$6; printf \"%.0f\\n\", (total-idle)*100/total}' /proc/stat" 2>/dev/null | tail -1)
RAM=$(guest "awk '/MemTotal/ {t=\$2} /MemAvailable/ {a=\$2} END {if(t && a) printf \"%.0f\\n\", (t-a)*100/t}' /proc/meminfo" 2>/dev/null | tail -1)

# Mangohud config with available fields
MANGOHUD_CONFIG="position=top-left,fps,frametime,gpu_name,vulkan_driver,cpu_stats,cpu_temp,gpu_stats,gpu_temp,ram"

# Fields we want to display
MANGOHUD_FIELDS_OK="fps,frametime,gpu_name,vulkan_driver,cpu_stats,ram"
MANGOHUD_FIELDS_MISSING="gpu_stats,gpu_temp,cpu_temp"
[ -n "$GPU_STATS" ] && MANGOHUD_FIELDS_OK="$MANGOHUD_FIELDS_OK,gpu_stats" && MANGOHUD_FIELDS_MISSING=${MANGOHUD_FIELDS_MISSING/gpu_stats,}
[ -n "$GPU_TEMP" ] && MANGOHUD_FIELDS_OK="$MANGOHUD_FIELDS_OK,gpu_temp" && MANGOHUD_FIELDS_MISSING=${MANGOHUD_FIELDS_MISSING/gpu_temp,}
[ -n "$CPU_TEMP" ] && MANGOHUD_FIELDS_OK="$MANGOHUD_FIELDS_OK,cpu_temp" && MANGOHUD_FIELDS_MISSING=${MANGOHUD_FIELDS_MISSING/cpu_temp,}

echo "MANGOHUD_FIELDS_OK=$MANGOHUD_FIELDS_OK"
echo "MANGOHUD_FIELDS_MISSING=$MANGOHUD_FIELDS_MISSING"

# Run vkcube with MangoHud
echo "== Running vkcube with MangoHud overlay"
mkdir -p "$L/tm"
cat > "$L/tm/vkcube-mh.sh" <<EOF
#!/bin/sh
export VK_ICD_FILENAMES=$ICD_GUEST
export MANGOHUD=1 MANGOHUD_CONFIG=$MANGOHUD_CONFIG
timeout 25s mangohud vkcube 2>&1 | tee /tmp/vkcube-mh.log
EOF
adbd push "$L/tm/vkcube-mh.sh" "$RFS/tmp/vkcube-mh.sh" >/dev/null
adbd shell "chmod 755 $RFS/tmp/vkcube-mh.sh"
guest "/tmp/vkcube-mh.sh" &
VKPID=\$!
sleep 3

# Wait for Vulkan debug output
sleep 3

# Kill the process

# Screenshot
echo "== Taking screenshot"
mkdir -p docs/screens
adbd exec-out screencap -p > docs/screens/T371-mangohud.png
echo "Screenshot saved to docs/screens/T371-mangohud.png"

# Export results
export MANGOHUD_FIELDS_OK MANGOHUD_FIELDS_MISSING RENDERER
echo "MANGOHUD_CONFIG=$MANGOHUD_CONFIG"

echo "T371: DONE"
echo "MANGOHUD_FIELDS_OK=$MANGOHUD_FIELDS_OK"
echo "MANGOHUD_FIELDS_MISSING=$MANGOHUD_FIELDS_MISSING"
echo "RENDERER=$RENDERER"
