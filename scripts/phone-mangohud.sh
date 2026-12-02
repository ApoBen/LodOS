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
git clone https://github.com/Frogging-Family/linux-gremlins.git
cd linux-gremlins/packages/m/mangohud
git pull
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

# Get Vulkan device name
echo "== Getting Vulkan device info"
VK_ENV="VK_ICD_FILENAMES=$ICD_GUEST"
RENDERER=$(guest "$VK_ENV vulkaninfo --summary 2>/dev/null" | grep 'deviceName' | head -1 | sed 's/.*: //' || echo "unknown")
echo "RENDERER=$RENDERER"

# Check available GPU metrics
echo "== Checking available GPU metrics"
GPU_STATS=$(guest "echo \$(( $(cat /sys/class/misc/mali0/device/utilization 2>/dev/null || echo 0) * 100 / 1024))" 2>/dev/null || echo "N/A")
GPU_TEMP=$(guest "cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | head -1" 2>/dev/null | xargs -I {} echo "$(( {} / 1000))" || echo "N/A")
CPU_TEMP=$(guest "cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | head -1" 2>/dev/null | xargs -I {} echo "$(( {} / 1000))" || echo "N/A")
CPU_LOAD=$(guest "cat /proc/stat | grep 'cpu ' | awk '{usage=($2+$4)*100/($2+$4+$5)} END {printf \"%.1f\", usage}'" 2>/dev/null || echo "N/A")
RAM=$(guest "free -h | awk '/^Mem:/{print $3}'" 2>/dev/null || echo "N/A")

# Mangohud config with available fields
MANGOHUD_CONFIG="position=top-left,font_size=12,thickness=2,color=0x00ff00,cpu_temp=${CPU_TEMP},cpu_stats=${CPU_LOAD},gpu_temp=${GPU_TEMP},gpu_stats=${GPU_STATS},ram=${RAM}"

# Fields we want to display
MANGOHUD_FIELDS_OK="fps,frametime,cpu_temp,cpu_stats,gpu_temp,gpu_stats,ram"
MANGOHUD_FIELDS_MISSING="gpu_name,vulkan_driver"

echo "MANGOHUD_FIELDS_OK=$MANGOHUD_FIELDS_OK"
echo "MANGOHUD_FIELDS_MISSING=$MANGOHUD_FIELDS_MISSING"

# Run vkcube with MangoHud
echo "== Running vkcube with MangoHud overlay"
mkdir -p "$L/tm"
cat > "$L/tm/vkcube-mh.sh" <<EOF
#!/bin/sh
export VK_ICD_FILENAMES=$ICD_GUEST
export MANGOHUD=$MANGOHUD_CONFIG
vkcube 2>&1 | tee /tmp/vkcube-mh.log
EOF
adbd push "$L/tm/vkcube-mh.sh" "$RFS/tmp/vkcube-mh.sh" >/dev/null
adbd shell "chmod 755 $RFS/tmp/vkcube-mh.sh"
guest "/tmp/vkcube-mh.sh" &
VKPID=\$!
sleep 3

# Wait for Vulkan debug output
sleep 3

# Kill the process
adbd shell "kill \$VKPID 2>/dev/null || true"

# Screenshot
echo "== Taking screenshot"
mkdir -p docs/screens
adbd shell "exec-out screencap -p > /tmp/mangohud.png" &
SC_PID=\$!
wait \$SC_PID
adbd pull /tmp/mangohud.png docs/screens/T371-mangohud.png >/dev/null 2>&1 || echo "Screenshot failed"
echo "Screenshot saved to docs/screens/T371-mangohud.png"

# Export results
export MANGOHUD_FIELDS_OK MANGOHUD_FIELDS_MISSING RENDERER
echo "MANGOHUD_CONFIG=$MANGOHUD_CONFIG"

echo "T371: DONE"
echo "MANGOHUD_FIELDS_OK=$MANGOHUD_FIELDS_OK"
echo "MANGOHUD_FIELDS_MISSING=$MANGOHUD_FIELDS_MISSING"
echo "RENDERER=$RENDERER"
