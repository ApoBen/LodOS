#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T452: slim the phone app rootfs (files/rootfs) in place with scripts/rootfs-slim.sh --in-place,
# then smoke the desktop (phoc/phosh, nautilus + gnome-text-editor window, apt).
# usage: scripts/phone-rootfs-slim.sh | tee orch/logs/T452-phone-slim.out
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.."
source orch/env.sh
ADB=(adb); [[ -n "${ANDROID_SERIAL:-}" ]] && ADB+=( -s "$ANDROID_SERIAL" )
PKG=org.lodos.app
BASE=/data/user/0/$PKG
RFS=$BASE/files/rootfs
L=/data/local/tmp/lodos
OUT=build/phone-rootfs-slim
mkdir -p "$OUT"
rm -f "$OUT"/*

dump=$("${ADB[@]}" shell "dumpsys package $PKG" | tr -d '\r')
nlib=$(sed -n 's/.*legacyNativeLibraryDir=//p' <<<"$dump" | head -1)
if [[ -z "$nlib" ]]; then code=$(sed -n 's/.*codePath=//p' <<<"$dump" | head -1); nlib="$code/lib"; fi
NLIB="$nlib/arm64"

# Helper run as app uid: runs argv inside the app guest via the app's bundled proot (as in phone-nautilus.sh).
cat >"$OUT/slim-guest.sh" <<GUEST_RUNNER
#!/system/bin/sh
B=$BASE; R=$RFS
mkdir -p \$B/cache/proot-tmp \$B/files/shm
export PROOT_TMP_DIR=\$B/cache/proot-tmp PROOT_LOADER=$NLIB/libproot_loader.so
exec $NLIB/libproot.so -0 -r \$R --link2symlink --sysvipc --kill-on-exit -b /dev -b \$B/files/shm:/dev/shm -b /proc -b /sys \
  -w /root /usr/bin/env -i HOME=/root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin TERM=xterm "\$@"
GUEST_RUNNER
"${ADB[@]}" shell mkdir -p "$L"
"${ADB[@]}" push "$OUT/slim-guest.sh" "$L/slim-guest.sh" >/dev/null
"${ADB[@]}" push scripts/rootfs-slim.sh "$L/rootfs-slim.sh" >/dev/null
"${ADB[@]}" shell "run-as $PKG cp $L/rootfs-slim.sh $RFS/root/rootfs-slim.sh"
guest() { "${ADB[@]}" shell run-as "$PKG" sh "$L/slim-guest.sh" "$@"; }

if [ "${SLIM_DONE:-0}" = 1 ]; then
  # Resume after an interrupted run: slim already applied; BEFORE comes from the recorded run log.
  echo "PHONE_ROOTFS_BEFORE_MB=$(grep -oP '^PHONE_ROOTFS_BEFORE_MB=\K[0-9]+' orch/logs/T452-phone-slim.out | tail -1)"
else
  echo "PHONE_ROOTFS_BEFORE_MB=$("${ADB[@]}" shell "run-as $PKG du -sm files/rootfs 2>/dev/null" | tr -d '\r' | awk '{print $1}' | tail -1)"
  guest /bin/bash /root/rootfs-slim.sh --in-place /
fi
echo "PHONE_ROOTFS_AFTER_MB=$("${ADB[@]}" shell "run-as $PKG du -sm files/rootfs 2>/dev/null" | tr -d '\r' | awk '{print $1}' | tail -1)"

# Smoke 1: desktop session comes up (same start path as scripts/phone-nautilus.sh).
"${ADB[@]}" shell am force-stop "$PKG" || true
bash "$(git rev-parse --show-toplevel)/scripts/logcat-rotate.sh" "${ADB[@]}"
"${ADB[@]}" shell am start-foreground-service -n "$PKG/.session.GuestSessionService" \
  -a org.lodos.app.session.START --ez sdcard_granted false --ez debug_external_display true >/dev/null
sleep 1
"${ADB[@]}" shell am start -W -n "$PKG/.DisplayActivity" --es client session >/dev/null
ready=0
for _ in $(seq 1 120); do
  if "${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r' | grep -qE '(^|/)phosh([[:space:]]|$)'; then ready=1; break; fi
  sleep 1
done
sleep 5
psout=$("${ADB[@]}" shell 'ps -A -o NAME' | tr -d '\r')
phoc_ok=0; phosh_ok=0
grep -qE '(^|/)phoc([[:space:]]|$)' <<<"$psout" && phoc_ok=1
grep -qE '(^|/)phosh([[:space:]]|$)' <<<"$psout" && phosh_ok=1
echo "PHONE_PHOC_ALIVE=$phoc_ok"
echo "PHONE_PHOSH_ALIVE=$phosh_ok"

# Smoke 2: nautilus + gnome-text-editor map a Wayland toplevel (T320 probe; COLD_MS>0 = mapped).
startup=$(bash scripts/phone-app-startup.sh 2>&1 || true)
echo "$startup" | { grep -E '^APP=(nautilus|gnome-text-editor) ' || true; } | sed 's/^/PHONE_/'
mapped=0
for app in nautilus gnome-text-editor; do
  ms=$(grep -oP "^APP=$app COLD_MS=\K[0-9]+" <<<"$startup" | tail -1 || true)
  [ -n "${ms:-}" ] && [ "$ms" -gt 0 ] && mapped=$((mapped+1))
done

# Smoke 3: apt works after slimming. Lists are cleaned by the slim, so refresh, simulate, then re-clean.
cat >"$OUT/apt-smoke.sh" <<'APT_SMOKE'
#!/bin/sh
apt-get update -qq >/dev/null 2>&1 && apt-get -s install -y hello >/dev/null && echo APT_SIM_OK
apt-get clean; rm -rf /var/lib/apt/lists/*; rm -f /root/apt-smoke.sh
APT_SMOKE
"${ADB[@]}" push "$OUT/apt-smoke.sh" "$L/apt-smoke.sh" >/dev/null
"${ADB[@]}" shell "run-as $PKG cp $L/apt-smoke.sh $RFS/root/apt-smoke.sh"
apt_out=$(guest /bin/sh /root/apt-smoke.sh 2>&1 || true)
apt_ok=0; grep -q APT_SIM_OK <<<"$apt_out" && apt_ok=1
echo "PHONE_APT_SIM=$apt_ok"

"${ADB[@]}" shell am force-stop "$PKG" || true

smoke=0
[ "$phoc_ok" = 1 ] && [ "$phosh_ok" = 1 ] && [ "$ready" = 1 ] && [ "$mapped" = 2 ] && [ "$apt_ok" = 1 ] && smoke=1
echo "PHONE_SMOKE_OK=$smoke"
