#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Purpose: build wxtest, install the debug APK on the phone, and compare SELinux domains and W^X exec between the app uid and run-as shell.
# Usage: scripts/phone-wx-domains.sh (no args; reads $ANDROID_SERIAL via adb if set)
# Needs: phone, pc (gradle/ndk build)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source orch/env.sh
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
quote() { local s=${1//\'/\'\\\'\'}; printf "'%s'" "$s"; }
(cd android && ./gradlew --no-daemon --console=plain -q -Pkotlin.compiler.execution.strategy=in-process :app:assembleDebug) >/dev/null
bash scripts/build-wxtest.sh >/dev/null
"${ADB[@]}" install -r android/app/build/outputs/apk/debug/app-debug.apk >/dev/null
"${ADB[@]}" push build/wxtest/arm64/wxtest /data/local/tmp/lodos/wxtest >/dev/null
"${ADB[@]}" shell run-as "$PKG" mkdir -p files/run
"${ADB[@]}" shell run-as "$PKG" cp /data/local/tmp/lodos/wxtest files/run/wxtest
"${ADB[@]}" shell run-as "$PKG" chmod 755 files/run/wxtest
app=$(bash scripts/phone-appexec.sh 'cat /proc/self/attr/current; echo; ./wxtest' | tr -d '\000\r')
runas=$("${ADB[@]}" shell "run-as '$PKG' sh -c $(quote 'cat /proc/self/attr/current; echo; cd files/run; ./wxtest')" | tr -d '\000\r')
app_domain=$(sed -n '1p' <<<"$app" | tr -d '\r')
app_a=$(sed -n 's/^CASE a=\([^ ]*\).*/\1/p' <<<"$app" | tail -1)
runas_domain=$(sed -n '1p' <<<"$runas")
runas_a=$(sed -n 's/^CASE a=\([^ ]*\).*/\1/p' <<<"$runas" | tail -1)
printf 'APP_DOMAIN=%s\nAPP_CASE_A=%s\nRUNAS_DOMAIN=%s\nRUNAS_CASE_A=%s\n' "$app_domain" "${app_a:-unknown}" "$runas_domain" "${runas_a:-unknown}"
if [[ "$app_a" == ok ]]; then
  wine_log=$(bash scripts/phone-appexec.sh 'cd ../gn; export HOME="$PWD/imagefs/home/xuser" USER=xuser TMPDIR="$PWD/imagefs/usr/tmp" PREFIX="$PWD/imagefs/usr" WINEPREFIX="$PWD/imagefs/home/xuser/.wine" PATH="$PWD/imagefs/opt/wine/bin:$PWD/imagefs/usr/bin" LD_LIBRARY_PATH="$PWD/imagefs/usr/lib:/system/lib64" ANDROID_SYSVSHM_SERVER="$PWD/imagefs/usr/tmp/.sysvshm/SM0" FONTCONFIG_PATH="$PWD/imagefs/usr/etc/fonts" XDG_DATA_DIRS="$PWD/imagefs/usr/share" XDG_CONFIG_DIRS="$PWD/imagefs/usr/etc/xdg" VK_LAYER_PATH="$PWD/imagefs/usr/share/vulkan/implicit_layer.d:$PWD/imagefs/usr/share/vulkan/explicit_layer.d" WINE_NO_DUPLICATE_EXPLORER=1 WINE_DISABLE_FULLSCREEN_HACK=1 WINE_X11FORCEGLX=1 WINE_GST_NO_GL=1 ANDROID_RESOLV_DNS=8.8.4.4 WINE_NEW_NDIS=1 HODLL=libwow64fex.dll EVSHIM_WINE=1 EVSHIM_SHM_NAME=controller-shm0 EVSHIM_SHM_ID=1 EVSHIM_MAX_PLAYERS=4 LD_PRELOAD="$PWD/imagefs/usr/lib/libandroid-sysvshm.so" DISPLAY=:1; imagefs/opt/wine/bin/wine --version; WINEDEBUG=warn+all imagefs/opt/wine/bin/wine wineboot -u')
  prot_err=$(grep -c 'failed to set' <<<"$wine_log" || true)
  printf 'APP_WINEBOOT_PROT_ERR=%s\n' "$prot_err"
fi
