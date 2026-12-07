#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# T409: GameNative Bionic imagefs + Box64/Wine displayed on LodOS game mode.
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
if [[ "${1:-}" == --game-mode ]]; then shift; fi
STAGE_ONLY=
if [[ "${1:-}" == --stage-only ]]; then
  [[ $# -eq 2 ]] || { echo "usage: $0 --stage-only <directory>" >&2; exit 2; }
  STAGE_ONLY=$2
  shift 2
fi
EXE=
ARGS=()
if [[ "${1:-}" == --exe ]]; then
  [[ $# -ge 2 ]] || { echo "usage: $0 [--game-mode] [--exe <path> [args...]]" >&2; exit 2; }
  EXE=$2
  shift 2
  ARGS=("$@")
elif [[ $# -gt 0 ]]; then
  echo "usage: $0 [--game-mode] [--stage-only <directory> | --exe <path> [args...]]" >&2
  exit 2
fi
source orch/env.sh
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
APK=android/app/build/outputs/apk/debug/app-debug.apk
L=/data/local/tmp/lodos/T409
BASE=/data/user/0/$PKG
OUT=build/T409
IMAGE=build/gamenative/imagefs-bionic
mkdir -p "$OUT" docs/screens

[[ -f build/gamenative/box64/box64 && -f build/gamenative/wine-arm64ec/bin/wine ]] || {
  bash scripts/fetch-gamenative.sh
}
[[ -d "$IMAGE/usr/lib" ]] || {
  mkdir -p "$IMAGE"
  tar -xJf build/gamenative/downloads/imagefs_bionic.txz -C "$IMAGE"
}

# Assemble the exact payload used by the phone path once. In stage-only mode
# this is the final output; on phone it is packed into the existing app files.
stage_runtime() {
  local dest=$1
  rm -rf "$dest"
  mkdir -p "$dest/imagefs" "$dest/wine" "$dest/imagefs/home/xuser" "$dest/imagefs/usr/bin" "$dest/imagefs/usr/tmp" "$dest/imagefs/opt"
  tar -C "$IMAGE" --exclude=./usr/lib/libc.so --exclude=./usr/lib/libdl.so --exclude=./usr/lib/terminfo -cf - . | tar -C "$dest/imagefs" -xf -
  ln -s /system/lib64/libc.so "$dest/imagefs/usr/lib/libc.so"
  ln -s /system/lib64/libdl.so "$dest/imagefs/usr/lib/libdl.so"
  ln -s ../share/terminfo "$dest/imagefs/usr/lib/terminfo"
  # GameNative ImageFs.winePath resolves to imagefs/opt/wine.
  tar -C build/gamenative/wine-arm64ec -cf - bin lib share | tar -C "$dest/wine" -xf -
  ln -sfn ../../wine "$dest/imagefs/opt/wine"
  # Proton's launch profile sets PREFIX=imagefs/usr; expose its builtin DLLs
  # through that prefix as GameNative's Bionic loader expects.
  ln -sfn ../../../wine/lib/wine "$dest/imagefs/usr/lib/wine"
  install -m 755 build/gamenative/box64/box64 "$dest/imagefs/usr/bin/box64"
  zstd -dc build/gamenative/downloads/proton-9.0-arm64ec_container_pattern.tzst | tar -xf - -C "$dest/imagefs/home/xuser"
  mkdir -p "$dest/imagefs/home/xuser/.wine/dosdevices"
  # The ARM64EC container pattern has Windows' system32 skeleton but no
  # builtin links. Wineboot on Android exits before creating them; expose the
  # matching Proton ARM64EC DLLs and program entry points using Wine's normal
  # prefix links, resolved through imagefs/opt/wine.
  local system32="$dest/imagefs/home/xuser/.wine/drive_c/windows/system32"
  mkdir -p "$system32"
  local dll
  for dll in "$dest"/wine/lib/wine/aarch64-windows/*.{dll,exe,drv}; do
    [[ -f "$dll" ]] || continue
    [[ -e "$system32/${dll##*/}" || -L "$system32/${dll##*/}" ]] && continue
    ln -s "../../../../../../opt/wine/lib/wine/aarch64-windows/${dll##*/}" "$system32/${dll##*/}"
  done
  rm -f "$dest/imagefs/home/xuser/.wine/dosdevices/z:"
  ln -s / "$dest/imagefs/home/xuser/.wine/dosdevices/z:"
}

if [[ -n "$STAGE_ONLY" ]]; then
  source orch/env.sh
  stage_runtime "$STAGE_ONLY"
  kernel32=$(find "$STAGE_ONLY/wine" -type f -path '*/aarch64-windows/kernel32.dll' -print -quit)
  [[ -n "$kernel32" ]] || kernel32=$(find "$STAGE_ONLY/wine" -type f -name kernel32.dll -print -quit)
  printf 'KERNEL32=%s\n' "$kernel32"
  # Android/Bionic libraries supplied by the device are not part of the staged payload.
  IGNORE_ANDROID_LIBS=(libc.so libm.so libdl.so liblog.so libandroid.so libvulkan.so libEGL.so libGLESv2.so libc++_shared.so)
  missing=()
  declare -A available=()
  while IFS= read -r -d '' lib; do available["${lib##*/}"]=1; done < <(find "$STAGE_ONLY" \( -path '*/imagefs/usr/lib/*' -o -path '*/wine/lib/*' \) \( -type f -o -type l \) -print0 2>/dev/null)
  while IFS= read -r -d '' elf; do
    readelf -h "$elf" 2>/dev/null | grep -q 'Machine:.*AArch64' || continue
    while IFS= read -r needed; do
      [[ -n "$needed" ]] || continue
      [[ -n "${available[$needed]:-}" ]] && continue
      ignored=0
      for ign in "${IGNORE_ANDROID_LIBS[@]}"; do [[ "$needed" == "$ign" ]] && ignored=1; done
      (( ignored )) || missing+=("$needed")
    done < <(readelf -d "$elf" 2>/dev/null | sed -n 's/.*Shared library: \[\([^]]*\)\].*/\1/p')
  done < <(find "$STAGE_ONLY" -type f \( -name wine -o -name wine64 -o -name wineserver -o -name box64 \) -print0)
  unique_missing=()
  if ((${#missing[@]})); then mapfile -t unique_missing < <(printf '%s\n' "${missing[@]}" | sort -u); fi
  printf 'MISSING_LIBS=%d\n' "${#unique_missing[@]}"
  for lib in "${unique_missing[@]}"; do printf 'MISSING:%s\n' "$lib"; done
  if [[ -n "$kernel32" && -f "$kernel32" ]] && ((${#unique_missing[@]} == 0)); then echo STAGE_OK=1; else echo STAGE_OK=0; fi
  exit 0
fi

[[ -f "$APK" ]] || { echo "missing $APK"; exit 1; }

# Keep the one installed app and its targetSdk 28 configuration.
"${ADB[@]}" install -r "$APK" >/dev/null
target=$("${ADB[@]}" shell dumpsys package "$PKG" | tr -d '\r' | sed -n 's/.*targetSdk=\([0-9]*\).*/\1/p' | head -1)
[[ "$target" == 28 ]] || { echo "TARGET_SDK=$target expected=28"; exit 1; }
"${ADB[@]}" shell mkdir -p "$L"
"${ADB[@]}" shell run-as "$PKG" rm -rf files/gn/imagefs files/gn/wine
"${ADB[@]}" shell run-as "$PKG" mkdir -p files/gn/imagefs files/gn/wine files/gn/imagefs/home/xuser/.wine files/run
stage_runtime "$OUT/stage"
tar -C "$OUT/stage/imagefs" -cf "$OUT/imagefs.tar" .
tar -C "$OUT/stage/wine" -cf "$OUT/wine.tar" .
"${ADB[@]}" push "$OUT/imagefs.tar" "$L-imagefs.tar" >/dev/null
"${ADB[@]}" push "$OUT/wine.tar" "$L-wine.tar" >/dev/null
"${ADB[@]}" shell mkdir -p "$L"
"${ADB[@]}" shell run-as "$PKG" tar -C files/gn/imagefs -xf "$L-imagefs.tar"
"${ADB[@]}" shell run-as "$PKG" tar -C files/gn/wine -xf "$L-wine.tar"
"${ADB[@]}" push build/gamenative/box64/box64 "$L-box64" >/dev/null
"${ADB[@]}" shell run-as "$PKG" cp "$L-box64" files/gn/imagefs/usr/bin/box64
"${ADB[@]}" shell run-as "$PKG" chmod 755 files/gn/imagefs/usr/bin/box64
"${ADB[@]}" shell run-as "$PKG" mkdir -p files/gn/imagefs/usr/tmp
ndk_clang=$(find "${ANDROID_HOME:-$HOME/development/android}/ndk" -path '*/bin/aarch64-linux-android28-clang' -type f 2>/dev/null | sort -V | tail -1)
[[ -n "$ndk_clang" ]] || { echo 'missing Android NDK clang'; exit 1; }
"$ndk_clang" -O2 -Wall -Wextra tools/execmemprobe.c -o "$OUT/execmemprobe"
"${ADB[@]}" push "$OUT/execmemprobe" "$L/execmemprobe" >/dev/null
"${ADB[@]}" shell run-as "$PKG" cp "$L/execmemprobe" files/run/execmemprobe
"${ADB[@]}" shell run-as "$PKG" chmod 755 files/run/execmemprobe

# Start LodOS directly in game mode: no phoc/phosh. Xwayland is the guest's
# rootful server and a direct Wayland client of DisplayActivity's lodos-wl.
"${ADB[@]}" shell am force-stop "$PKG"
"${ADB[@]}" shell run-as "$PKG" rm -f files/run/wayland-0 files/run/wayland-0.lock
"${ADB[@]}" shell am start-foreground-service -n "$PKG/org.lodos.app.session.GuestSessionService" \
  -a org.lodos.app.session.START --ez sdcard_granted false --ez debug_external_display true >/dev/null
sleep 1
hud_args=()
if [[ "${LODOS_HUD:-0}" == 1 ]]; then hud_args+=(--ez hud true); fi
"${ADB[@]}" shell am start -W -n "$PKG/org.lodos.app.DisplayActivity" "${hud_args[@]}" --es client session >/dev/null
for _ in $(seq 1 90); do
  "${ADB[@]}" shell run-as "$PKG" test -S files/run/wayland-0 && break
  sleep 1
done
"${ADB[@]}" shell run-as "$PKG" test -S files/run/wayland-0 || { echo 'DISPLAY_SESSION=0'; exit 1; }

dump=$("${ADB[@]}" shell dumpsys package "$PKG" | tr -d '\r')
nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$dump" | head -1)/arm64
proot="$nlib/libproot.so"; loader="$nlib/libproot_loader.so"
guest=$'#!/bin/sh\nset -eu\nexport XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=wayland-0\nrm -f /tmp/.X11-unix/X1\nsystemctl stop lodos-phosh.service lodos-phoc.service 2>/dev/null || true
Xwayland :1 -fullscreen -shm -extension MIT-SHM -noreset -ac >/tmp/T409-xwayland.log 2>&1 &\nXP=$!\ntrap \'kill "$XP" 2>/dev/null || true; wait "$XP" 2>/dev/null || true\' EXIT INT TERM\nfor n in $(seq 100); do [ -S /tmp/.X11-unix/X1 ] && break; sleep .1; done\n[ -S /tmp/.X11-unix/X1 ] || { cat /tmp/T409-xwayland.log; exit 1; }\necho XWAYLAND_READY\nwhile :; do sleep 2; done\n'
printf '%s' "$guest" > "$OUT/game-mode.sh"
"${ADB[@]}" push "$OUT/game-mode.sh" "$L/game-mode.sh" >/dev/null
remote="export PROOT_TMP_DIR=$BASE/cache/proot-tmp PROOT_LOADER=$loader; $proot -0 -r $BASE/files/rootfs --link2symlink --sysvipc --kill-on-exit -b /dev -b /proc -b /sys -b $BASE/files/run:/run/lodos -b $L:/mnt/lodos -w /root /usr/bin/env -i HOME=/root PATH=/usr/bin:/bin XDG_RUNTIME_DIR=/run/lodos WAYLAND_DISPLAY=wayland-0 /bin/sh /mnt/lodos/game-mode.sh"
"${ADB[@]}" shell "run-as $PKG sh -c '$remote >/data/user/0/$PKG/files/run/T409-xwayland-launch.log 2>&1 &'" >/dev/null
ready=0
for _ in $(seq 1 100); do
  if "${ADB[@]}" shell run-as "$PKG" grep -q XWAYLAND_READY files/run/T409-xwayland-launch.log 2>/dev/null; then ready=1; break; fi
  sleep .2
done
[[ $ready == 1 ]] || { "${ADB[@]}" shell run-as "$PKG" cat files/run/T409-xwayland-launch.log; exit 1; }

# GameNative Bionic launcher env: HOME/USER/TMPDIR and the Wine paths follow
# BionicProgramLauncherComponent.java:336-375; X11/GStreamer/DNS settings follow
# :387-393; Box64 defaults follow :979-990. WINEDLLPATH/WINELOADER/WINESERVER
# point to the matching installed Wine tree for its bin wrappers. ARM64EC Wine is
# native Bionic and runs outside proot with its matching fresh container pattern.
shell_quote() { local s=${1//\'/\'\\\'\'}; printf "'%s'" "$s"; }
launch=(imagefs/opt/wine/bin/winecfg)
if [[ -n "$EXE" ]]; then launch=("$EXE" "${ARGS[@]}"); fi
quoted_launch=
for arg in "${launch[@]}"; do quoted_launch+=" $(shell_quote "$arg")"; done
# GameNative BionicProgramLauncherComponent.java at f674209:314-321,334-393,413-432 sets the
# common HOME/PATH/LD_LIBRARY_PATH, Android sysvshm, font/XDG, Wine, and DNS
# vars. Its addBox64EnvVars at :976-990 is only for non-ARM64EC; this Proton is
# ARM64EC, so do not set BOX64_* here. getFinalCommand at :756-764 launches the
# Wine binary directly and sets HODLL=libwow64fex.dll for the FEXCore emulator.
# The legacy targetSdk 28 APK uses the non-modern LD_LIBRARY_PATH branch (:363-365).
# GameNative preloads its app-native libevshim.so (:413-432); LodOS does not ship that
# GameNative-only library, so retain the available imagefs sysvshm preload only.
if [[ -n "$EXE" ]]; then
  wine_launch="imagefs/opt/wine/bin/wine${quoted_launch}"
else
  wine_launch="imagefs/opt/wine/bin/winecfg"
fi
run="cd /data/user/0/org.lodos.app/files/gn; export HOME=\$PWD/imagefs/home/xuser USER=xuser TMPDIR=\$PWD/imagefs/usr/tmp PREFIX=\$PWD/imagefs/usr WINEPREFIX=\$PWD/imagefs/home/xuser/.wine PATH=\$PWD/imagefs/opt/wine/bin:\$PWD/imagefs/usr/bin WINELOADER=\$PWD/wine/bin/wine WINESERVER=\$PWD/wine/bin/wineserver LD_LIBRARY_PATH=\$PWD/imagefs/usr/lib:\$PWD/wine/lib/wine/aarch64-unix:\$PWD/wine/lib:/system/lib64 ANDROID_SYSVSHM_SERVER=\$PWD/imagefs/usr/tmp/.sysvshm/SM0 FONTCONFIG_PATH=\$PWD/imagefs/usr/etc/fonts XDG_DATA_DIRS=\$PWD/imagefs/usr/share XDG_CONFIG_DIRS=\$PWD/imagefs/usr/etc/xdg VK_LAYER_PATH=\$PWD/imagefs/usr/share/vulkan/implicit_layer.d:\$PWD/imagefs/usr/share/vulkan/explicit_layer.d WINE_NO_DUPLICATE_EXPLORER=1 WINE_DISABLE_FULLSCREEN_HACK=1 WINE_X11FORCEGLX=1 WINE_GST_NO_GL=1 ANDROID_RESOLV_DNS=8.8.4.4 WINE_NEW_NDIS=1 HODLL=libwow64fex.dll EVSHIM_WINE=1 EVSHIM_SHM_NAME=controller-shm0 EVSHIM_SHM_ID=1 EVSHIM_MAX_PLAYERS=4 LD_PRELOAD=\$PWD/imagefs/usr/lib/libandroid-sysvshm.so DISPLAY=:1; echo APP_DOMAIN=\$(cat /proc/self/attr/current); /data/user/0/org.lodos.app/files/run/execmemprobe /data/user/0/org.lodos.app/files/gn/wine/lib/wine/aarch64-windows/ntdll.dll > /data/user/0/org.lodos.app/files/run/T409-execmemprobe.log 2>&1; imagefs/opt/wine/bin/wine --version; WINEDEBUG=+loaddll,+module,warn+all imagefs/opt/wine/bin/wine wineboot -u > /data/user/0/org.lodos.app/files/run/T409-wineboot.log 2>&1; echo WINEBOOT_RC=\$?; imagefs/opt/wine/bin/wine cmd /c ver > /data/user/0/org.lodos.app/files/run/T409-ver.log 2>&1; echo CMD_RC=\$?; WINEDEBUG=+loaddll,+module,+x11drv,warn+all ${wine_launch} >/data/user/0/org.lodos.app/files/run/T409-wine.log 2>&1 & echo \$! > /data/user/0/org.lodos.app/files/run/T409-wine.pid; sleep 25"
set +e
"${ADB[@]}" shell run-as "$PKG" rm -f files/run/appexec.log
"${ADB[@]}" shell "am start -W -n '$PKG/.WineLauncherActivity' --es cmd $(shell_quote "$run; echo APPEXEC_DONE")" >"$OUT/run.log" 2>&1
rc=$?
set -e
cat "$OUT/run.log"
for _ in $(seq 1 60); do
  if "${ADB[@]}" shell run-as "$PKG" grep -q APPEXEC_DONE files/run/appexec.log 2>/dev/null; then break; fi
  sleep 1
done
"${ADB[@]}" shell run-as "$PKG" cat files/run/appexec.log 2>/dev/null || true
"${ADB[@]}" shell run-as "$PKG" cat files/run/T409-wineboot.log 2>/dev/null | head -300 > docs/research/T409-wineboot.log || true
"${ADB[@]}" shell run-as "$PKG" cat files/run/T409-execmemprobe.log 2>/dev/null > docs/research/T409-execmemprobe.log || true
"${ADB[@]}" shell run-as "$PKG" cat files/run/T409-wine.log 2>/dev/null > docs/research/T409-winecfg.log || true
"${ADB[@]}" shell run-as "$PKG" cat files/run/T409-ver.log 2>/dev/null > "$OUT/ver.log" || true
ver=$(sed -n 's/.*\(wine-[0-9][0-9.]*\).*/\1/p' "$OUT/run.log" | head -1)
[[ -n "$ver" ]] || ver=$("${ADB[@]}" shell run-as "$PKG" cat files/run/appexec.log | sed -n 's/.*\(wine-[0-9][0-9.]*\).*/\1/p' | head -1 | tr -d '\r')
ver=${ver#wine-}
[[ -n "$ver" ]] && echo "WINE_VER=$ver" || echo 'WINE_VER=unavailable'
echo 'GAME_MODE=1 XWAYLAND=1'
"${ADB[@]}" shell am start -n "$PKG/org.lodos.app.DisplayActivity" --es client session >/dev/null 2>&1 || true
sleep 2
top=$("${ADB[@]}" shell dumpsys activity activities | tr -d '\r' | grep topResumedActivity || true)
echo "DISPLAY_ACTIVITY=$([[ "$top" == *"$PKG/org.lodos.app.DisplayActivity"* || "$top" == *"$PKG/.DisplayActivity"* ]] && echo 1 || echo 0)"
window=0
if "${ADB[@]}" shell run-as "$PKG" ps -A | grep -E '[w]inecfg|[w]ine64' >/dev/null && ! "${ADB[@]}" shell run-as "$PKG" grep -qE 'could not load kernel32|failed to start wineboot|Assertion.*failed|failed to set .*protection' files/run/T409-wine.log; then
  "${ADB[@]}" shell screencap -p "$L/T409-wine.png"
  "${ADB[@]}" pull "$L/T409-wine.png" docs/screens/T409-wine.png >/dev/null
  window=1
fi
echo "WINE_WINDOW=$window"
echo "RUN_RC=$rc"
"${ADB[@]}" shell run-as "$PKG" cat files/run/T409-wine.log 2>/dev/null | tail -20 || true
# Stop only the two T409-owned processes recorded by this runner.
"${ADB[@]}" shell run-as "$PKG" sh -c 'test ! -f files/run/T409-wine.pid || kill "$(cat files/run/T409-wine.pid)" 2>/dev/null || true'
"${ADB[@]}" shell run-as "$PKG" sh -c 'pkill -f "game-mode.sh" 2>/dev/null || true'
"${ADB[@]}" shell run-as "$PKG" sh -c 'pkill -x Xwayland 2>/dev/null || true'
