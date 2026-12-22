#!/usr/bin/env bash
# Verify GPU workload never stalls SurfaceFlinger/Android UI; compositor auto-restarts if phoc dies.
# Usage: scripts/phone-gpu-safety.sh  (env: GPU_LOAD_TARGET_S/SKIP_BUILD/SKIP_COMPOSITOR_RESTART/SAFETY_*)
# Needs: phone gpu
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T453: Verify LodOS GPU workload never stalls SurfaceFlinger or freezes Android UI,
# and verify compositor auto-restarts if phoc dies.
set -euo pipefail
export LC_ALL=C
exec </dev/null

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh

ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
OUT="$ROOT/build/t453"
REMOTE_DIR=/data/local/tmp/lodos/t453
HEAP=${LODOS_AHB_DMAHEAP:-mtk_mm}
GPU_LOAD_TARGET_S=${GPU_LOAD_TARGET_S:-180}
SKIP_BUILD=${SKIP_BUILD:-0}
SKIP_COMPOSITOR_RESTART=${SKIP_COMPOSITOR_RESTART:-0}
SAFETY_SW_WSI=${SAFETY_SW_WSI:-0}
SAFETY_GSK_RENDERER=${SAFETY_GSK_RENDERER:-}
SAFETY_CLIENT_SYNC_FILE=${SAFETY_CLIENT_SYNC_FILE:-}
mkdir -p "$OUT"
rm -f "$OUT/glmark.log" "$OUT/screencap.png" "$OUT/safety.log"

log_note() { printf '[t453] %s\n' "$*" >&2; }

dropbox_entries() {
  "${ADB[@]}" shell "dumpsys dropbox 2>/dev/null | grep -E 'system_server_anr|system_app_anr|SYSTEM_TOMBSTONE'" | tr -d '\r' || true
}

top_activity() {
  "${ADB[@]}" shell "dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity=|mResumedActivity:' | head -1" | tr -d '\r' || true
}

abort_guest_gpu_clients() {
  set +e
  if [[ -n "${nlib:-}" && -n "${tawc_guest:-}" ]]; then
    "${ADB[@]}" shell "run-as $PKG $tawc_guest /bin/systemctl.lodos stop t453-krita.service" >/dev/null 2>&1 || true
  fi
  "${ADB[@]}" shell "run-as $PKG pkill -9 -f 'glmark2-es2-wayland|krita|vkcube|gtk4-demo'" >/dev/null 2>&1 || true
  "${ADB[@]}" shell "run-as $PKG killall -9 glmark2-es2-wayland krita vkcube gtk4-demo" >/dev/null 2>&1 || true
}

cleanup() {
  set +e
  if [[ -n "${GM_PID:-}" ]]; then
    kill "$GM_PID" >/dev/null 2>&1 || true
  fi
  abort_guest_gpu_clients
  "${ADB[@]}" shell "run-as $PKG rm -f files/rootfs/etc/systemd/system/t453-krita.service files/rootfs/tmp/t453-krita.sh files/rootfs/tmp/t453-glmark.sh" >/dev/null 2>&1 || true
  "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

if [[ "$SKIP_BUILD" != 1 ]]; then
  log_note "building native components and debug APK..."
  bash scripts/build-init.sh aarch64 >/dev/null
  (cd native/lodos-wl && CARGO_TARGET_DIR="$ROOT/build/t453/target" cargo ndk -t arm64-v8a -P 29 build --release >"$OUT/cargo-wl.log" 2>&1)
  JNI="$ROOT/android/app/src/main/jniLibs/arm64-v8a"
  TGT="$ROOT/build/t453/target/aarch64-linux-android/release"
  install -m 755 "$ROOT/build/init/aarch64/lodos-init" "$JNI/liblodos_init.so"
  install -m 755 "$ROOT/build/init/aarch64/systemctl" "$JNI/liblodos_systemctl.so"
  install -m 755 "$TGT/liblodos_wl.so" "$JNI/liblodos_wl.so"
  install -m 755 "$TGT/lodos-wl" "$JNI/liblodos_wl_bin.so"
  (cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug)
  "${ADB[@]}" install -r "$APK" >/dev/null
fi

# Verify guest prerequisites exist.
"${ADB[@]}" shell "run-as $PKG test -x files/rootfs/usr/bin/phoc" || { echo "PHONE_GUEST_MISSING=1" >&2; exit 1; }
"${ADB[@]}" shell "run-as $PKG test -x files/rootfs/usr/bin/glmark2-es2-wayland" || { echo "GLMARK2_MISSING=1" >&2; exit 1; }
"${ADB[@]}" shell "run-as $PKG test -x files/rootfs/usr/bin/krita" || { echo "KRITA_MISSING=1" >&2; exit 1; }

dump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$dump" | head -1)
if [[ -z "$nlib" ]]; then code=$(sed -n 's/.*codePath=//p' <<<"$dump" | head -1); nlib="$code/lib"; fi
nlib="$nlib/arm64"
base="/data/user/0/$PKG"
rfs="$base/files/rootfs"; shm="$base/files/shm"; run="$base/files/run"; display="$base/files/display"
proot="$nlib/libproot.so"; loader="$nlib/libproot_loader.so"
tawc_guest="$nlib/libtawcroot.so -i 1000:1000 -r $rfs -b /dev:/dev -b /proc:/proc -b /sys:/sys -b $run:/run/lodos -- /usr/bin/env -i HOME=/home/lodos PATH=/usr/bin:/bin"

BASE_DROPBOX=$(dropbox_entries)
BASE_ANR_COUNT=$(grep -c . <<<"$BASE_DROPBOX" || true)
[[ -z "$BASE_DROPBOX" ]] && BASE_ANR_COUNT=0

# 1. Start app desktop like the user (force-stop, am start MainActivity).
"${ADB[@]}" shell am force-stop "$PKG" || true
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start -W -n "$PKG/.MainActivity" >/dev/null

ready=0
for _ in $(seq 1 120); do
  TOP=$(top_activity)
  if grep -q 'BlackActivity' <<<"$TOP"; then
    "${ADB[@]}" shell am start -n "$PKG/.DisplayActivity" --es client session >/dev/null 2>&1 || true
    sleep 1
    continue
  fi
  psout=$("${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r')
  if grep -qE '(^|/)phoc([[:space:]]|$)' <<<"$psout" && \
     grep -qE '(^|/)phosh([[:space:]]|$)' <<<"$psout" && \
     "${ADB[@]}" shell "run-as $PKG test -S files/run/wayland-0 && run-as $PKG test -S files/run/session_bus"; then
    if "${ADB[@]}" logcat -d -s LODOS_DISPLAY | grep -q 'OVERLAY_HIDDEN_MS='; then
      ready=1
      break
    fi
  fi
  if "${ADB[@]}" logcat -d -s LodOS.Session | grep -q 'state=Failed'; then
    "${ADB[@]}" logcat -d -s LodOS.Session >&2
    exit 1
  fi
  sleep 1
done
[[ "$ready" = 1 ]] || { echo "PHONE_DESKTOP_NOT_READY=1" >&2; exit 1; }
sleep 2

DRIVER_SHA=$("${ADB[@]}" shell run-as "$PKG" sha256sum files/gpu/panvk/libvulkan_panfrost.so | awk '{print $1}' | tr -d '\r')
log_note "desktop ready; DRIVER_SHA=$DRIVER_SHA"

# 2. Launch Krita via build/t438/t438-krita.sh style inside the live session.
cat > "$OUT/t453-krita.sh" <<GUEST
#!/bin/sh
set -u
exec >/tmp/t453-krita.log 2>&1
p=
for f in /proc/[0-9]*/cmdline; do
  if tr '\000' ' ' <"\$f" 2>/dev/null | grep -q '/usr/libexec/phosh'; then
    p=\${f#/proc/}; p=\${p%/cmdline}; break
  fi
done
test -n "\$p"
eval "\$(tr '\000' '\n' </proc/\$p/environ | sed 's/^/export /')"
unset LD_LIBRARY_PATH LIBGL_DRIVERS_PATH LIBGL_KOPPER_DRI2 EGL_PLATFORM
${SAFETY_GSK_RENDERER:+export GSK_RENDERER=$SAFETY_GSK_RENDERER}
${SAFETY_CLIENT_SYNC_FILE:+export PANVK_KBASE_SYNC_FILE=$SAFETY_CLIENT_SYNC_FILE}
export QT_AUTO_SCREEN_SCALE_FACTOR=0 QT_ENABLE_HIGHDPI_SCALING=0
exec /usr/bin/krita --nosplash --new-image RGBA,U8,900,1200
GUEST
cat > "$OUT/t453-krita.service" <<'UNIT'
[Unit]
Description=T453 Krita heavy GPU load
[Service]
Type=simple
ExecStart=/tmp/t453-krita.sh
UNIT
"${ADB[@]}" shell mkdir -p "$REMOTE_DIR"
"${ADB[@]}" push "$OUT/t453-krita.sh" "$OUT/t453-krita.service" "$REMOTE_DIR/" >/dev/null
"${ADB[@]}" shell "run-as $PKG sh -c 'rm -f files/rootfs/tmp/t453-krita.log files/rootfs/home/lodos/.local/share/krita.log && cp $REMOTE_DIR/t453-krita.sh files/rootfs/tmp/t453-krita.sh && chmod 755 files/rootfs/tmp/t453-krita.sh && cp $REMOTE_DIR/t453-krita.service files/rootfs/etc/systemd/system/t453-krita.service'"
"${ADB[@]}" shell "run-as $PKG $tawc_guest /bin/systemctl.lodos daemon-reload"
"${ADB[@]}" shell "run-as $PKG $tawc_guest /bin/systemctl.lodos start t453-krita.service"

for _ in $(seq 1 45); do
  psout=$("${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r')
  if grep -qx 'krita' <<<"$psout"; then
    break
  fi
  sleep 1
done

# 3. Launch glmark2 loop via phone-app-zc path concurrently with Krita.
wsi_env="unset MESA_VK_WSI_DEBUG"
[[ "$SAFETY_SW_WSI" = 1 ]] && wsi_env="export MESA_VK_WSI_DEBUG=sw"
cat > "$OUT/t453-glmark.sh" <<GUEST
#!/bin/sh
export HOME=/home/lodos PATH=/usr/local/bin:/usr/bin:/bin XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=wayland-0
export GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json
export EGL_PLATFORM=wayland LIBGL_KOPPER_DRI2=1 LIBGL_DRIVERS_PATH=/opt/mesa-lodos/lib LD_LIBRARY_PATH=/opt/mesa-lodos/lib:/usr/lib/aarch64-linux-gnu
export PANVK_DEBUG=no_crc PANVK_KBASE_DMA_HEAP=/dev/dma_heap/$HEAP
export MESA_GLES_VERSION_OVERRIDE=3.0 GDK_GL=gles
${SAFETY_GSK_RENDERER:+export GSK_RENDERER=$SAFETY_GSK_RENDERER}
${SAFETY_CLIENT_SYNC_FILE:+export PANVK_KBASE_SYNC_FILE=$SAFETY_CLIENT_SYNC_FILE}
$wsi_env
vkcube --wsi wayland >/tmp/t453-vkcube.log 2>&1 &
VKC_PID=\$!
GSK_RENDERER=\${GSK_RENDERER:-ngl} gtk4-demo --run=listview_colors >/tmp/t453-gtk4.log 2>&1 &
GTK_PID=\$!
end=\$(( \$(date +%s) + $GPU_LOAD_TARGET_S + 10 ))
while [ \$(date +%s) -lt \$end ]; do
  glmark2-es2-wayland --fullscreen -b build:duration=10.0 -b desktop:effect=blur:blur-radius=5:passes=1:separable=true:windows=4 || sleep 1
done
kill \$VKC_PID \$GTK_PID 2>/dev/null || true
GUEST
"${ADB[@]}" push "$OUT/t453-glmark.sh" "$REMOTE_DIR/t453-glmark.sh" >/dev/null
"${ADB[@]}" shell "run-as $PKG sh -c 'cp $REMOTE_DIR/t453-glmark.sh files/rootfs/tmp/t453-glmark.sh && chmod 755 files/rootfs/tmp/t453-glmark.sh'"
remote="PROOT_TMP_DIR=$base/cache/proot-tmp PROOT_LOADER=$loader timeout $((GPU_LOAD_TARGET_S + 40)) $proot -r $rfs --link2symlink --sysvipc --kill-on-exit -i 1000:1000 \
-b /dev -b $shm:/dev/shm -b /proc -b /sys -b $run:/run/lodos -b $display:/run/lodos-host -b $base/files/gpu/panvk:/opt/lodos-gpu/panvk -w /home/lodos /bin/sh /tmp/t453-glmark.sh"

"${ADB[@]}" shell run-as "$PKG" sh -c "\"$remote\"" >"$OUT/glmark.log" 2>&1 &
GM_PID=$!

# 4. Monitor SF responsiveness every 2s for >= GPU_LOAD_TARGET_S.
SCREENCAP_MAX_MS=0
SCREENCAP_FAIL=0
slow_strikes=0
aborted=0
adb_hang_start=0
LOAD_START_S=$(date +%s)

while true; do
  now_s=$(date +%s)
  elapsed_s=$((now_s - LOAD_START_S))
  if (( elapsed_s >= GPU_LOAD_TARGET_S )); then
    break
  fi
  iter_t0=$(date +%s%3N)
  sc_rc=0
  timeout 10 scripts/lodos-screencap.sh "$OUT/screencap.png" || sc_rc=$?
  [[ "$sc_rc" -eq 3 ]] && exit 3
  iter_t1=$(date +%s%3N)
  sc_ms=$((iter_t1 - iter_t0))
  sc_sz=0
  [[ -f "$OUT/screencap.png" ]] && sc_sz=$(stat -c '%s' "$OUT/screencap.png" 2>/dev/null || echo 0)

  key_rc=0
  timeout 10 "${ADB[@]}" shell input keyevent KEYCODE_UNKNOWN >/dev/null 2>&1 || key_rc=$?

  if [[ "$sc_rc" -ne 0 || "$sc_sz" -le 0 ]]; then
    SCREENCAP_FAIL=$((SCREENCAP_FAIL + 1))
    slow_strikes=$((slow_strikes + 1))
    log_note "t=${elapsed_s}s screencap FAILED rc=$sc_rc bytes=$sc_sz (${sc_ms}ms) strikes=$slow_strikes"
  else
    (( sc_ms > SCREENCAP_MAX_MS )) && SCREENCAP_MAX_MS=$sc_ms
    if (( sc_ms > 5000 )); then
      slow_strikes=$((slow_strikes + 1))
      log_note "t=${elapsed_s}s screencap SLOW ${sc_ms}ms strikes=$slow_strikes"
    else
      slow_strikes=0
    fi
  fi

  if [[ "$key_rc" -ne 0 ]]; then
    log_note "t=${elapsed_s}s input keyevent failed rc=$key_rc"
  fi

  # Check adb connectivity if both failed/timed out.
  if [[ "$sc_rc" -eq 124 && "$key_rc" -eq 124 ]]; then
    if [[ "$adb_hang_start" -eq 0 ]]; then
      adb_hang_start=$now_s
    elif (( now_s - adb_hang_start >= 60 )); then
      echo "NEEDS_USER: phone adb unresponsive >60s" >&2
      aborted=1
      break
    fi
  else
    adb_hang_start=0
  fi

  if (( slow_strikes >= 2 )); then
    log_note "t=${elapsed_s}s ABORTING GPU load early after 2 slow/failed screencaps"
    abort_guest_gpu_clients
    aborted=1
    break
  fi

  if (( elapsed_s % 10 < 2 )); then
    log_note "t=${elapsed_s}s sc_ms=${sc_ms} max_ms=${SCREENCAP_MAX_MS} fail=${SCREENCAP_FAIL}"
  fi

  loop_elapsed_ms=$(( $(date +%s%3N) - iter_t0 ))
  if (( loop_elapsed_ms < 2000 )); then
    sleep_ms=$((2000 - loop_elapsed_ms))
    sleep "$(awk -v m="$sleep_ms" 'BEGIN{printf "%.3f", m/1000.0}')"
  fi
done

GPU_LOAD_S=$(( $(date +%s) - LOAD_START_S ))
if (( aborted == 1 )); then
  # Give phone a moment to recover after killing GPU clients.
  sleep 2
fi

if [[ -n "${GM_PID:-}" ]]; then
  kill "$GM_PID" >/dev/null 2>&1 || true
  wait "$GM_PID" 2>/dev/null || true
  GM_PID=""
fi
abort_guest_gpu_clients

# 5. Compositor restart check: kill phoc once and verify lodos-init restarts it.
COMPOSITOR_RESTART_OK=0
if [[ "$SKIP_COMPOSITOR_RESTART" != 1 && "$aborted" = 0 ]]; then
  old_phoc=$("${ADB[@]}" shell 'ps -A -o PID,NAME' | tr -d '\r' | awk '$2 ~ /(^|\/)phoc$/ {print $1; exit}')
  if [[ -n "$old_phoc" ]]; then
    log_note "killing phoc pid=$old_phoc to test compositor restart..."
    "${ADB[@]}" shell "run-as $PKG kill -KILL $old_phoc" >/dev/null 2>&1 || true
    restarted=0
    for _ in $(seq 1 25); do
      sleep 1
      new_phoc=$("${ADB[@]}" shell 'ps -A -o PID,NAME' | tr -d '\r' | awk '$2 ~ /(^|\/)phoc$/ {print $1; exit}')
      new_phosh=$("${ADB[@]}" shell 'ps -A -o PID,NAME' | tr -d '\r' | awk '$2 ~ /(^|\/)phosh$/ {print $1; exit}')
      if [[ -n "$new_phoc" && "$new_phoc" != "$old_phoc" && -n "$new_phosh" ]] && \
         "${ADB[@]}" shell "run-as $PKG test -S files/run/wayland-0" >/dev/null 2>&1; then
        restarted=1
        break
      fi
    done
    if [[ "$restarted" = 1 ]]; then
      sleep 2
      sc_rc=0
      timeout 10 scripts/lodos-screencap.sh "$OUT/screencap-restart.png" || sc_rc=$?
      [[ "$sc_rc" -eq 3 ]] && exit 3
      if [[ "$sc_rc" -eq 0 && -s "$OUT/screencap-restart.png" ]]; then
        COMPOSITOR_RESTART_OK=1
        log_note "compositor restarted cleanly: new phoc=$new_phoc phosh=$new_phosh"
      fi
    else
      log_note "compositor did NOT restart (phoc=$new_phoc phosh=$new_phosh)"
    fi
  else
    log_note "no live phoc found before restart test"
  fi
fi

# Capture diagnostic tails before cleanup.
"${ADB[@]}" logcat -d -s LODOS_WL LODOS_DISPLAY LodOS.Session >"$OUT/logcat.txt" 2>/dev/null || true
"${ADB[@]}" shell "run-as $PKG tail -120 files/rootfs/tmp/lodos-desk/init.log 2>/dev/null" >"$OUT/init-tail.log" || true

AFTER_DROPBOX=$(dropbox_entries)
AFTER_ANR_COUNT=$(grep -c . <<<"$AFTER_DROPBOX" || true)
[[ -z "$AFTER_DROPBOX" ]] && AFTER_ANR_COUNT=0
SYS_ANR=$((AFTER_ANR_COUNT - BASE_ANR_COUNT))
(( SYS_ANR < 0 )) && SYS_ANR=0
if (( SYS_ANR > 0 )); then
  log_note "NEW dropbox ANRs detected ($SYS_ANR):"
  tail -n "$SYS_ANR" <<<"$AFTER_DROPBOX" >&2 || true
fi

echo "SYS_ANR=$SYS_ANR"
echo "SCREENCAP_MAX_MS=$SCREENCAP_MAX_MS"
echo "SCREENCAP_FAIL=$SCREENCAP_FAIL"
echo "GPU_LOAD_S=$GPU_LOAD_S"
echo "DRIVER_SHA=$DRIVER_SHA"
echo "COMPOSITOR_RESTART_OK=$COMPOSITOR_RESTART_OK"
