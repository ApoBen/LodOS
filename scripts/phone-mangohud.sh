#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# MangoHud overlay on phone PanVK GPU desktop with promo screenshot
# Usage: ./phone-mangohud.sh (builds guest MangoHud, runs glmark2, captures PNG)
# Needs: phone, gpu (PanVK+zink), adb, ADB_SERIAL environment
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# MangoHud overlay on phone PanVK GPU desktop with promo screenshot
# Usage: ./phone-mangohud.sh (builds guest MangoHud, runs glmark2, captures PNG)
# Needs: phone, gpu (PanVK+zink), adb, ADB_SERIAL environment

source "$(dirname "$0")/phone-guest-lib.sh"

PKG=org.lodos.app
ICD_GUEST=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json
T371_HOST=/data/local/tmp/lodos/t371
PNG=docs/screens/T371-mangohud.png
OUT=build/t371
mkdir -p "$OUT" docs/screens

CLIENT_PID=
WAS_BLACK=0
cleanup() {
  set +e
  if [ "$WAS_BLACK" = 1 ]; then
    "${ADB[@]}" shell am start -n "$PKG/.BlackActivity" >/dev/null 2>&1 || true
  fi
  [ -z "$CLIENT_PID" ] || { kill "$CLIENT_PID" 2>/dev/null; wait "$CLIENT_PID" 2>/dev/null; }
  "${ADB[@]}" shell "if [ -f $T371_HOST/stat.pid ]; then kill \$(cat $T371_HOST/stat.pid) 2>/dev/null; fi; rm -rf $T371_HOST" >/dev/null 2>&1 || true
  "${ADB[@]}" shell "run-as $PKG rm -rf files/t371-panvk files/run/t371-glmark.log" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

# 1. Ensure kbase PanVK (with VK_KHR_wayland_surface) + patched Mesa zink/kopper EGL exist in phone guest.
PANVK_BUILD=${PANVK_BUILD:-build/panvk-kbase-glibc} bash scripts/phone-guest-panvk.sh
bash scripts/phone-mesa-egl-build.sh

# 2. Install Debian 13 (trixie) mangohud + GPU client packages in both PanVK guest and app desktop guest.
guest 'export DEBIAN_FRONTEND=noninteractive; need=""; for p in mangohud vulkan-tools glmark2-es2-wayland fonts-dejavu-core; do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done; [ -z "$need" ] || { apt-get update -qq && apt-get install -y -qq --no-install-recommends $need && apt-get clean; }; command -v mangohud >/dev/null'

PKGDUMP=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
NLIB=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$PKGDUMP" | head -1)
if [ -z "$NLIB" ]; then
  CODE=$(sed -n 's/.*codePath=//p' <<<"$PKGDUMP" | head -1)
  NLIB="$CODE/lib"
fi
NLIB="$NLIB/arm64"
APP_BASE=/data/user/0/$PKG

cat > "$OUT/app_pkgs.sh" <<'EOS'
#!/bin/sh
set -e
need=""
for p in mangohud vulkan-tools glmark2-es2-wayland fonts-dejavu-core; do
  dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"
done
if [ -n "$need" ]; then
  apt-get update -qq
  apt-get install -y -qq --no-install-recommends $need
  apt-get clean
fi
command -v mangohud >/dev/null
EOS
"${ADB[@]}" shell "mkdir -p $T371_HOST && chmod 755 /data/local/tmp /data/local/tmp/lodos $T371_HOST 2>/dev/null || true"
"${ADB[@]}" push "$OUT/app_pkgs.sh" "$T371_HOST/app_pkgs.sh" >/dev/null
"${ADB[@]}" shell "chmod 644 $T371_HOST/app_pkgs.sh && run-as $PKG sh -c 'PROOT_TMP_DIR=$APP_BASE/cache/proot-tmp PROOT_LOADER=$NLIB/libproot_loader.so $NLIB/libproot.so -0 -r $APP_BASE/files/rootfs --link2symlink --sysvipc --kill-on-exit -b /dev -b /proc -b /sys -b $T371_HOST:/mnt/t371 -w /root /usr/bin/env -i HOME=/root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin DEBIAN_FRONTEND=noninteractive /bin/sh /mnt/t371/app_pkgs.sh'"

# 3. Ensure the org.lodos.app Phosh desktop session is running.
if ! "${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r' | grep -qE '(^|/)phosh([[:space:]]|$)'; then
  "${ADB[@]}" shell am start-foreground-service -n "$PKG/.session.GuestSessionService" \
    -a org.lodos.app.session.START --ez sdcard_granted false --ez debug_external_display true >/dev/null
  sleep 1
  "${ADB[@]}" shell am start -W -n "$PKG/.DisplayActivity" --es client session >/dev/null
  for _ in $(seq 1 90); do
    "${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r' | grep -qE '(^|/)phosh([[:space:]]|$)' && break
    sleep 1
  done
  sleep 3
fi

# 4. Stage kbase PanVK and /opt/mesa-lodos into app_data_file storage so SELinux permits PROT_EXEC mmap.
"${ADB[@]}" shell "
  mkdir -p $T371_HOST/panvk
  cp -f $RFS/opt/lodos-gpu/panvk/libvulkan_panfrost.so $RFS/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json $T371_HOST/panvk/
  chmod 755 /data/local/tmp /data/local/tmp/lodos $T371_HOST $T371_HOST/panvk $T371_HOST/panvk/libvulkan_panfrost.so 2>/dev/null || true
  chmod 644 $T371_HOST/panvk/panfrost_icd.aarch64.json
  run-as $PKG sh -c 'mkdir -p files/t371-panvk && cp -f $T371_HOST/panvk/libvulkan_panfrost.so $T371_HOST/panvk/panfrost_icd.aarch64.json files/t371-panvk/ && chmod 755 files/t371-panvk/libvulkan_panfrost.so && chmod 644 files/t371-panvk/panfrost_icd.aarch64.json'
  if ! run-as $PKG test -r files/rootfs/opt/mesa-lodos/lib/libEGL.so.1; then
    tar -C $RFS/opt -cf $T371_HOST/mesa-lodos.tar mesa-lodos
    chmod 644 $T371_HOST/mesa-lodos.tar
    run-as $PKG sh -c 'mkdir -p files/rootfs/opt && rm -rf files/rootfs/opt/mesa-lodos && tar -C files/rootfs/opt -xf $T371_HOST/mesa-lodos.tar'
  fi
"

# 5. Probe Vulkan renderer and rootless readable metric sources (never fake unavailable numbers).
VK_SUMMARY=$(guest "VK_ICD_FILENAMES=$ICD_GUEST vulkaninfo --summary 2>/dev/null" | tr -d '\r')
RENDERER=$(awk -F'= ' '/deviceName/{print $2; exit}' <<<"$VK_SUMMARY" | sed 's/^[[:space:]]*//')
DRIVER_NAME=$(awk -F'= ' '/driverName/{print $2; exit}' <<<"$VK_SUMMARY" | sed 's/^[[:space:]]*//')
SOC_MODEL=$("${ADB[@]}" shell getprop ro.soc.model | tr -d '\r')

GPU_LOAD_FILE=$("${ADB[@]}" shell 'for f in /sys/class/misc/mali0/device/utilization /sys/kernel/gpu/gpu_busy /sys/class/devfreq/*mali*/load /sys/class/devfreq/*gpu*/load; do [ -r "$f" ] && echo "$f" && break; done; true' | tr -d '\r')
THERMAL_READABLE=$("${ADB[@]}" shell 'for f in /sys/class/thermal/thermal_zone*/temp /sys/class/hwmon/hwmon*/temp*_input; do [ -r "$f" ] && echo "$f" && break; done; true' | tr -d '\r')
PROC_STAT_OK=$("${ADB[@]}" shell '[ -r /proc/stat ] && echo 1 || echo 0' | tr -d '\r')
PROC_MEM_OK=$("${ADB[@]}" shell '[ -r /proc/meminfo ] && echo 1 || echo 0' | tr -d '\r')

OK_LIST=(fps frametime gpu_name vulkan_driver)
MISSING_LIST=()
if [ "$PROC_STAT_OK" = 1 ]; then OK_LIST+=(cpu_stats); else MISSING_LIST+=(cpu_stats); fi
if [ "$PROC_MEM_OK" = 1 ]; then OK_LIST+=(ram); else MISSING_LIST+=(ram); fi
if [ -n "$GPU_LOAD_FILE" ]; then OK_LIST+=(gpu_stats); else MISSING_LIST+=(gpu_stats); fi
if [ -n "$THERMAL_READABLE" ]; then
  OK_LIST+=(cpu_temp gpu_temp)
else
  MISSING_LIST+=(gpu_temp cpu_temp)
fi

MANGOHUD_FIELDS_OK=$(IFS=,; echo "${OK_LIST[*]}")
MANGOHUD_FIELDS_MISSING=$(IFS=,; echo "${MISSING_LIST[*]}")

# Mirror live kernel /proc/stat from shell uid (SELinux blocks untrusted_app from direct /proc/stat).
"${ADB[@]}" shell "
  cat /proc/stat > $T371_HOST/proc_stat && chmod 644 $T371_HOST/proc_stat
  nohup sh -c 'for _ in \$(seq 1 120); do cat /proc/stat > $T371_HOST/proc_stat.tmp && chmod 644 $T371_HOST/proc_stat.tmp && mv -f $T371_HOST/proc_stat.tmp $T371_HOST/proc_stat; sleep 0.25; done' >/dev/null 2>&1 &
  echo \$! > $T371_HOST/stat.pid
"

# 6. Build MangoHud config (reuse scripts/phone-gpu-client.sh zink/PanVK env).
EXTRA_TEXT=""
[ -n "$SOC_MODEL" ] && EXTRA_TEXT="${EXTRA_TEXT},cpu_text=${SOC_MODEL}"
case "${DRIVER_NAME,,}" in *panvk*) EXTRA_TEXT="${EXTRA_TEXT},gpu_text=PanVK" ;; esac
MANGOHUD_CONFIG="position=top-left,font_size=56,background_alpha=0.6,fps,frametime,frame_timing,gpu_name,vulkan_driver,cpu_stats,cpu_temp,gpu_stats,gpu_temp,ram${EXTRA_TEXT}"

cat > "$OUT/run_client.sh" <<EOS
#!/bin/sh
export HOME=/tmp
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export XDG_RUNTIME_DIR=/run/lodos
export WAYLAND_DISPLAY=wayland-0
export GALLIUM_DRIVER=zink
export MESA_LOADER_DRIVER_OVERRIDE=zink
export VK_ICD_FILENAMES=$ICD_GUEST
export EGL_PLATFORM=wayland
export LIBGL_KOPPER_DRI2=1
export LD_LIBRARY_PATH=/opt/mesa-lodos/lib:/usr/lib/aarch64-linux-gnu
export LIBGL_DRIVERS_PATH=/opt/mesa-lodos/lib
export MESA_VK_WSI_DEBUG=sw
export PANVK_DEBUG=no_crc
export MANGOHUD=1
export MANGOHUD_CONFIG='$MANGOHUD_CONFIG'
exec glmark2-es2-wayland -s 406x820 -b build:use-vbo=true:duration=22.0
EOS
"${ADB[@]}" push "$OUT/run_client.sh" "$T371_HOST/run_client.sh" >/dev/null
"${ADB[@]}" shell "chmod 644 $T371_HOST/run_client.sh && run-as $PKG sh -c 'rm -f files/run/t371-glmark.log; PROOT_TMP_DIR=$APP_BASE/cache/proot-tmp PROOT_LOADER=$NLIB/libproot_loader.so timeout 28 $NLIB/libproot.so -i 1000:1000 -r $APP_BASE/files/rootfs --link2symlink --sysvipc --kill-on-exit -b /dev -b $APP_BASE/files/shm:/dev/shm -b /proc -b $T371_HOST/proc_stat:/proc/stat -b /sys -b /dev/mali0 -b $APP_BASE/files/t371-panvk:/opt/lodos-gpu/panvk -b $APP_BASE/files/run:/run/lodos -b $T371_HOST:/mnt/t371 -w /tmp /usr/bin/env -i /bin/sh /mnt/t371/run_client.sh > $APP_BASE/files/run/t371-glmark.log 2>&1'" &
CLIENT_PID=$!

for _ in $(seq 1 30); do
  if "${ADB[@]}" shell "run-as $PKG grep -q 'GL_RENDERER:' files/run/t371-glmark.log" 2>/dev/null; then
    break
  fi
  sleep 0.5
done
# Let metrics settle before briefly unpausing BlackActivity for capture; client stays alive >=10s.
sleep 6

# 7. Pause keeper BlackActivity overlay only during capture, take screencap, and restore if needed.
FOCUS=$("${ADB[@]}" shell "dumpsys window | grep -E 'mCurrentFocus|mFocusedApp'" | tr -d '\r' || true)
grep -q 'BlackActivity' <<<"$FOCUS" && WAS_BLACK=1
"${ADB[@]}" shell am start -W -n "$PKG/.DisplayActivity" --es client session --ez start_session false >/dev/null
sleep 2.5
scripts/lodos-screencap.sh "$PNG"
if [ "$WAS_BLACK" = 1 ]; then
  "${ADB[@]}" shell am start -n "$PKG/.BlackActivity" >/dev/null 2>&1 || true
  WAS_BLACK=0
fi

wait "$CLIENT_PID" 2>/dev/null || true
CLIENT_PID=
"${ADB[@]}" shell "run-as $PKG cat files/run/t371-glmark.log" | tr -d '\r' > "$OUT/glmark.log" || true

GL_RENDERER=$(sed -n 's/.*GL_RENDERER:[[:space:]]*//p' "$OUT/glmark.log" | head -1)
grep -qiE 'mali|panvk' <<<"${GL_RENDERER:-$RENDERER}" || { echo "PanVK renderer not active: $GL_RENDERER" >&2; exit 1; }
[ -s "$PNG" ] || { echo "screenshot missing: $PNG" >&2; exit 1; }

echo "GL_RENDERER=${GL_RENDERER:-unknown}"
echo "MANGOHUD_FIELDS_OK=$MANGOHUD_FIELDS_OK"
echo "MANGOHUD_FIELDS_MISSING=$MANGOHUD_FIELDS_MISSING"
echo "RENDERER=$RENDERER"
