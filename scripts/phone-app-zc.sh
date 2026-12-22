#!/usr/bin/env bash
# App desktop session with DEFAULT settings, glmark2 vs phoc for zero-copy stats.
# Usage: phone-app-zc.sh [LODOS_AHB_DMAHEAP=mtk_mm GLMARK_BENCH=... ZC_CLIENT=glmark2|simple-shm]
# Needs: phone, gpu
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T389: app desktop session with DEFAULT settings (zero-copy on), glmark2 (zink/PanVK) ~30 s against the
# session's phoc, then APP_ZC_DMABUF / APP_SHM_COPY from lodos-wl's LODOS_WL_STATS (whole session).
# Prints: APP_ZC_DMABUF=<n> APP_SHM_COPY=<m> FPS_APP=<median> CRASH=0|1 (one per line). Uses ANDROID_SERIAL only.
# Needs the guest rootfs from scripts/phone-app-desktop-test.sh and glmark2 + /opt/mesa-lodos in it.
set -euo pipefail
export LC_ALL=C
exec </dev/null
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh
source scripts/phone-guest-lib.sh
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
OUT="$ROOT/build/t389"; PNG=docs/screens/T389-app-zc.png
JNI=android/app/src/main/jniLibs/arm64-v8a
TGT="$OUT/target/aarch64-linux-android/release"
HEAP=${LODOS_AHB_DMAHEAP:-mtk_mm}
BENCH=${GLMARK_BENCH:-build:duration=10.0}   # run 3x => ~30 s, FPS_APP = median of the three
ZC_CLIENT=${ZC_CLIENT:-glmark2}
case "$ZC_CLIENT" in
  glmark2|simple-shm) ;;
  *) echo "unsupported ZC_CLIENT=$ZC_CLIENT (use glmark2 or simple-shm)" >&2; exit 2 ;;
esac
mkdir -p "$OUT" docs/screens
rm -f "$OUT"/glmark.log "$OUT"/simple-shm.log "$OUT"/wl.log

# 1. build lodos-wl into build/t389 only (build/rs/arm64 belongs to other harnesses), stage it into the APK, install.
 bash scripts/phone-guest-panvk.sh >/dev/null
bash scripts/phone-wlroots-build.sh
WLR_LIB="$RFS/opt/wlr-lodos/lib/libwlroots-0.18.so"
"${ADB[@]}" shell "test -s $WLR_LIB" || { echo 'patched phone wlroots library missing' >&2; exit 1; }
mkdir -p "$OUT"
rm -rf "$OUT/wlr-lodos-lib"
"${ADB[@]}" pull "$RFS/opt/wlr-lodos/lib" "$OUT/wlr-lodos-lib" >/dev/null
(cd native/lodos-wl && CARGO_TARGET_DIR="$OUT/target" cargo ndk -t arm64-v8a -P 29 build --release >"$OUT/cargo.log" 2>&1)
install -m 755 "$TGT/liblodos_wl.so" "$JNI/liblodos_wl.so"
install -m 755 "$TGT/lodos-wl" "$JNI/liblodos_wl_bin.so"
(cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug)
"${ADB[@]}" install -r "$APK" >/dev/null
"${ADB[@]}" push "$OUT/wlr-lodos-lib" /data/local/tmp/lodos-app-wlr-lodos-lib >/dev/null
"${ADB[@]}" shell "run-as $PKG mkdir -p files/gpu/wlr-lodos && run-as $PKG rm -rf files/gpu/wlr-lodos/lib && run-as $PKG cp -a /data/local/tmp/lodos-app-wlr-lodos-lib files/gpu/wlr-lodos/lib && run-as $PKG chmod -R a+rX files/gpu/wlr-lodos/lib && rm -rf /data/local/tmp/lodos-app-wlr-lodos-lib"
"${ADB[@]}" shell "run-as $PKG test -x files/rootfs/usr/bin/phoc" || { echo 'PHONE_GUEST_MISSING=1; run scripts/phone-app-desktop-test.sh first' >&2; exit 1; }

# 2. DEFAULT settings (settings are never written here); start the session like the Start button + DisplayActivity.
"${ADB[@]}" shell am force-stop "$PKG" || true
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start-foreground-service -n "$PKG/.session.GuestSessionService" \
  -a org.lodos.app.session.START --ez sdcard_granted false --ez debug_external_display true >/dev/null
sleep 1
"${ADB[@]}" shell am start -W -n "$PKG/.DisplayActivity" --es client session >/dev/null
ready=0
for _ in $(seq 1 120); do
  "${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r' | grep -E '(^|/)phosh([[:space:]]|$)' >/dev/null && { ready=1; break; }
  sleep 1
done
[ "$ready" = 1 ] || { echo 'PHONE_DESKTOP_NOT_READY=1' >&2; echo APP_ZC_DMABUF=-1; echo APP_SHM_COPY=-1; echo FPS_APP=0; echo CRASH=1; exit 1; }
sleep 5

# 3. glmark2 inside the session (client of the app's phoc), same GPU env as scripts/phone-gpu-client.sh.
pkgdump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$pkgdump" | head -1)
if [ -z "$nlib" ]; then code=$(sed -n 's/.*codePath=//p' <<<"$pkgdump" | head -1); nlib="$code/lib"; fi
nlib="$nlib/arm64"
base=/data/user/0/$PKG; rfs=$base/files/rootfs; run=$base/files/run; shm=$base/files/shm; display=$base/files/display
benchargs=""; for _ in 1 2 3; do benchargs="$benchargs -b $BENCH"; done
if [[ $ZC_CLIENT == simple-shm ]]; then
  "${ADB[@]}" shell "run-as $PKG /system/bin/sh -c 'export PROOT_TMP_DIR=$base/cache/proot-tmp PROOT_LOADER=$nlib/libproot_loader.so; $nlib/libproot.so -0 -r $rfs --link2symlink --sysvipc -b /dev -b /proc -b /sys -w /root /usr/bin/env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin /bin/sh -c \"command -v weston-simple-shm >/dev/null 2>&1 || (export DEBIAN_FRONTEND=noninteractive; apt-get update -q && apt-get install -y -q --no-install-recommends weston)\"'" >"$OUT/weston-install.log" 2>&1
  CLIENT_CMD='timeout 20 weston-simple-shm'
else
  CLIENT_CMD="glmark2-es2-wayland --fullscreen $benchargs"
fi
inner="export HOME=/home/lodos PATH=/usr/local/bin:/usr/bin:/bin XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=wayland-0 \
GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json \
EGL_PLATFORM=wayland LIBGL_KOPPER_DRI2=1 LIBGL_DRIVERS_PATH=/opt/mesa-lodos/lib LD_LIBRARY_PATH=/opt/mesa-lodos/lib:/usr/lib/aarch64-linux-gnu \
PANVK_DEBUG=no_crc PANVK_KBASE_DMA_HEAP=/dev/dma_heap/$HEAP; unset MESA_VK_WSI_DEBUG; \
if [ -s /usr/local/lib/lodos/libt385bt.so ]; then export LD_PRELOAD=/usr/local/lib/lodos/libt385bt.so T385_BT_OUT=/tmp/t390-glmark-bt.txt T385_BT_DELAY=2; fi; \
exec $CLIENT_CMD"
remote="PROOT_TMP_DIR=$base/cache/proot-tmp PROOT_LOADER=$nlib/libproot_loader.so timeout 60 $nlib/libproot.so -r $rfs --link2symlink --sysvipc --kill-on-exit -i 1000:1000 \
-b /dev -b $shm:/dev/shm -b /proc -b /sys -b $run:/run/lodos -b $display:/run/lodos-host -b $base/files/gpu/panvk:/opt/lodos-gpu/panvk -w /home/lodos /bin/sh -c '$inner'"
CLIENT_LOG="$OUT/$([[ $ZC_CLIENT == simple-shm ]] && echo simple-shm || echo glmark).log"
PRE_STATS=$("${ADB[@]}" logcat -d -s LODOS_WL | tr -d '\r' | grep -o 'LODOS_WL_STATS dmabuf=[0-9]*' | tail -1 || true)
D_START=$(sed -n 's/.*dmabuf=\([0-9]*\).*/\1/p' <<<"$PRE_STATS"); D_START=${D_START:-0}
START_SECONDS=$(date +%s)
"${ADB[@]}" shell run-as "$PKG" sh -c "\"$remote\"" >"$CLIENT_LOG" 2>&1 &
GM=$!
if [[ $ZC_CLIENT == simple-shm ]]; then sleep 20; else sleep 12; fi
scripts/lodos-screencap.sh "$PNG"
wait "$GM" || true
ELAPSED=$(( $(date +%s) - START_SECONDS ))
sleep 4   # lodos-wl logs LODOS_WL_STATS every 3 s while the counters change

# 4. results from logcat (lodos-wl) and glmark2 output
DRIVER_SHA=$("${ADB[@]}" shell run-as "$PKG" sha256sum files/gpu/panvk/libvulkan_panfrost.so | awk '{print $1}' | tr -d '\r')
echo "DRIVER_SHA=$DRIVER_SHA"
"${ADB[@]}" logcat -d -s LODOS_WL LODOS_DISPLAY LodOS.Session | tr -d '\r' >"$OUT/wl.log" || true
STATS=$(grep -o 'LODOS_WL_STATS dmabuf=[0-9]* shm=[0-9]*' "$OUT/wl.log" | tail -1 || true)
D=$(sed -n 's/.*dmabuf=\([0-9]*\).*/\1/p' <<<"$STATS"); M=$(sed -n 's/.*shm=\([0-9]*\).*/\1/p' <<<"$STATS")
grep 'LODOS_ZC fallback' "$OUT/wl.log" | head -1 >&2 || true
if [[ $ZC_CLIENT == simple-shm ]]; then
  DELTA=$(( ${D:-0} - D_START ))
  (( DELTA < 0 )) && DELTA=0
  FPS=$(awk -v d="$DELTA" -v s="$ELAPSED" 'BEGIN{if(s>0) printf "%.2f",d/s; else print 0}')
else
  FPS=$(sed -n 's/.*FPS: \([0-9][0-9.]*\).*/\1/p' "$CLIENT_LOG" | sort -n | awk '{a[NR]=$1} END{if(NR) print a[int((NR+1)/2)]; else print 0}')
fi
CRASH=0
if [[ $ZC_CLIENT != simple-shm ]]; then
  grep -qiE 'segmentation fault|core dumped|Failed to create|GPU hang|device lost' "$CLIENT_LOG" && CRASH=1
  [ "$FPS" != 0 ] || CRASH=1
fi
"${ADB[@]}" logcat -d -b crash 2>/dev/null | grep -q "$PKG" && CRASH=1
echo "APP_ZC_DMABUF=${D:--1}"
echo "APP_SHM_COPY=${M:--1}"
echo "FPS_APP=$FPS"
echo "CRASH=$CRASH"
