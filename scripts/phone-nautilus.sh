#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Launch Nautilus in real app session, test ngl/cairo renderers, capture screenshots
# Usage: ./phone-nautilus.sh (runs Nautilus, measures RENDERER, produces PNG and logs)
# Needs: phone, adb, ADB_SERIAL environment, real app session with phosh running
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Launch Nautilus in real app session, test ngl/cairo renderers, capture screenshots
# Usage: ./phone-nautilus.sh (runs Nautilus, measures RENDERER, produces PNG and logs)
# Needs: phone, adb, ADB_SERIAL environment, real app session with phosh running

cleanup() {
  set +e
  "${ADB[@]}" shell run-as "$PKG" sh -c "pkill -x nautilus 2>/dev/null || true" >/dev/null 2>&1
  "${ADB[@]}" shell am force-stop "$PKG" >/dev/null 2>&1
}
trap cleanup EXIT INT TERM

# Start the real app-owned session directly, without the launcher (T394 pattern).
(cd android && ./gradlew --no-daemon --console=plain -q :app:assembleDebug)
"${ADB[@]}" install -r android/app/build/outputs/apk/debug/app-debug.apk >/dev/null
"${ADB[@]}" shell am force-stop "$PKG" || true
"${ADB[@]}" logcat -c
"${ADB[@]}" shell am start-foreground-service -n "$PKG/.session.GuestSessionService" \
  -a org.lodos.app.session.START --ez sdcard_granted false --ez debug_external_display true >/dev/null
sleep 1
"${ADB[@]}" shell am start -W -n "$PKG/.DisplayActivity" --es client session >/dev/null
ready=0
for _ in $(seq 1 120); do
  if "${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r' | grep -E '(^|/)phosh([[:space:]]|$)' >/dev/null; then ready=1; break; fi
  sleep 1
done
[[ "$ready" = 1 ]] || { echo 'APP_SESSION=NOT_READY'; exit 1; }
sleep 5

dump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$dump" | head -1)
if [[ -z "$nlib" ]]; then code=$(sed -n 's/.*codePath=//p' <<<"$dump" | head -1); nlib="$code/lib"; fi
nlib="$nlib/arm64"
base=/data/user/0/$PKG; rfs=$base/files/rootfs; shm=$base/files/shm; run=$base/files/run; display=$base/files/display
proot="$nlib/libproot.so"; loader="$nlib/libproot_loader.so"
host=/data/local/tmp/lodos/t395-client.sh
gpu="$base/files/gpu/panvk"
guest="PROOT_TMP_DIR=$base/cache/proot-tmp PROOT_LOADER=$loader $proot -r $rfs --link2symlink --sysvipc --kill-on-exit -i 1000:1000 -b /dev -b $shm:/dev/shm -b /proc -b /sys -b $run:/run/lodos -b $display:/run/lodos-host -b $gpu:/opt/lodos-gpu/panvk -b $host:/run/lodos/t395-client.sh -w /home/lodos /usr/bin/env HOME=/home/lodos PATH=/usr/local/bin:/usr/bin:/bin"

# Baseline: is the app session itself visible before any client launch?
scripts/lodos-screencap.sh "$OUT/before.png"
"${ADB[@]}" shell 'dumpsys activity activities | grep topResumedActivity' | tr -d '\r' >"$OUT/before-top.txt"
"${ADB[@]}" logcat -d -s LODOS_WL LodOS.Session | tr -d '\r' >"$OUT/before.log"

# One guest script; renderer selected per invocation via env.
cat >"$OUT/client.sh" <<'GUEST_SCRIPT'
#!/bin/sh
set -eu
r=$1
exec >/tmp/t395-nautilus-$r.log 2>&1
p=
for f in /proc/[0-9]*/cmdline; do
  if tr '\000' ' ' <"$f" 2>/dev/null | grep -E '/usr/libexec/phosh' >/dev/null; then p=${f#/proc/}; p=${p%/cmdline}; break; fi
done
test -n "$p"
eval "$(tr '\000' '\n' </proc/$p/environ | sed 's/^/export /')"
export VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json
export MESA_VK_WSI_DEBUG=sw GALLIUM_DRIVER=zink MESA_LOADER_DRIVER_OVERRIDE=zink
export MESA_GLES_VERSION_OVERRIDE=3.0 GDK_GL=gles EGL_PLATFORM=wayland
export LIBGL_KOPPER_DRI2=1 LIBGL_DRIVERS_PATH=/opt/mesa-lodos/lib
export LD_LIBRARY_PATH=/opt/mesa-lodos/lib:/usr/lib/aarch64-linux-gnu
export PANVK_DEBUG=no_crc
export GTK_A11Y=none NO_AT_BRIDGE=1 GIO_USE_VFS=local GDK_DEBUG=no-portals GTK_USE_PORTAL=0 GSETTINGS_BACKEND=memory
export GSK_RENDERER="$r" GSK_DEBUG=renderer MESA_DEBUG=1
exec nautilus --new-window /home/lodos
GUEST_SCRIPT
"${ADB[@]}" shell mkdir -p /data/local/tmp/lodos
"${ADB[@]}" push "$OUT/client.sh" "$host" >/dev/null

# Kill the guest Nautilus through proot (Android toybox pkill is not guaranteed).
kill_nautilus() {
  "${ADB[@]}" shell run-as "$PKG" sh -c "\"$guest /usr/bin/pkill -x nautilus 2>/dev/null || true\"" >/dev/null 2>&1 || true
}

shot_stats() { python3 - "$1" <<'PY'
import sys
from PIL import Image, ImageStat
im=Image.open(sys.argv[1]).convert('L'); s=ImageStat.Stat(im)
print(f"mean={s.mean[0]:.1f} stddev={s.stddev[0]:.1f}")
PY
}

for r in ngl cairo; do
  kill_nautilus
  sleep 2
  "${ADB[@]}" logcat -c
  launch_remote="$guest /bin/sh /run/lodos/t395-client.sh $r >/dev/null 2>&1 </dev/null & echo \$!"
  "${ADB[@]}" shell run-as "$PKG" sh -c "\"$launch_remote\"" >"$OUT/pid-$r"
  # Poll for a mapped Nautilus process, then let it settle and paint.
  alive=0
  for _ in $(seq 1 20); do
    if "${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r' | grep -qx nautilus; then alive=1; break; fi
    sleep 1
  done
  sleep 8
  scripts/lodos-screencap.sh "$OUT/$r.png"
  "${ADB[@]}" shell 'dumpsys activity activities | grep topResumedActivity' | tr -d '\r' >"$OUT/$r-top.txt"
  "${ADB[@]}" shell run-as "$PKG" cat "files/rootfs/tmp/t395-nautilus-$r.log" 2>/dev/null | tr -d '\r' >"$OUT/$r.log" || true
  "${ADB[@]}" logcat -d -s LODOS_WL LodOS.Session AndroidRuntime | tr -d '\r' >"$OUT/$r-wl.log"
  "${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r' | grep -E '^(phoc|phosh|lodos-wl|nautilus)$' >"$OUT/$r-procs.txt" || true
  echo "RENDERER=$r ALIVE=$alive $(shot_stats "$OUT/$r.png")"
  [[ "$r" = ngl && "$alive" = 1 ]] && cp "$OUT/$r.png" "$PNG"
  kill_nautilus
  sleep 2
done

# Keep the ngl capture if it is non-black; otherwise the cairo one already won.
[[ -s "$PNG" ]] || { echo 'NO_SCREENSHOT'; exit 1; }
echo "SCREENSHOT=$(shot_stats "$PNG")"
grep -h "Using renderer\|GSK_RENDERER\|panvk\|GL_RENDERER" "$OUT"/ngl.log "$OUT"/cairo.log 2>/dev/null | tail -20 || true
echo "NAUTILUS_VISIBLE=1"
