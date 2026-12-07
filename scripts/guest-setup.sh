#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Idempotent guest (Debian/proot) setup: apt/dpkg fixes for proot on Android + base packages.
# usage: scripts/guest-setup.sh   (needs scripts/phone-rootfs.sh done; PKGS env overrides package list)
# libpython3-stdlib: python3-minimal lacks multiprocessing (needed for ipc smoke)
set -euo pipefail
cd "$(dirname "$0")/.."
PKGS=${PKGS:-"dbus procps python3-minimal libpython3-stdlib"}
R="bash scripts/phone-run.sh"

t0=$(date +%s)
# 1) config fixes (all idempotent)
$R '
set -e
# apt: _apt sandbox user needs setgroups/seteuid -> unreliable under proot; run as (fake) root
mkdir -p /etc/apt/apt.conf.d /etc/dpkg/dpkg.cfg.d
printf "%s\n" "APT::Sandbox::User \"root\";" "Acquire::Retries \"3\";" "APT::Install-Recommends \"false\";" > /etc/apt/apt.conf.d/01lodos
# dpkg: fsync is slow on f2fs/fuse and pointless here
printf "%s\n" force-unsafe-io > /etc/dpkg/dpkg.cfg.d/01lodos
# android paranoid-network groups (supplementary gids leak into guest)
for g in aid_inet:3003 aid_net_raw:3004 aid_net_admin:3005 aid_net_bw_stats:3006 aid_net_bw_acct:3007 aid_everybody:9997; do
  n=${g%%:*}; id=${g##*:}
  grep -q "^$n:" /etc/group || echo "$n:x:$id:root" >> /etc/group
done
# DNS (keep existing if non-empty regular file)
if [ -L /etc/resolv.conf ] || ! grep -q "^nameserver" /etc/resolv.conf 2>/dev/null; then
  rm -f /etc/resolv.conf; printf "nameserver 8.8.8.8\nnameserver 1.1.1.1\n" > /etc/resolv.conf
fi
# no init system: keep maintainer scripts from trying to start services
printf "#!/bin/sh\nexit 101\n" > /usr/sbin/policy-rc.d; chmod 755 /usr/sbin/policy-rc.d
echo cfg-ok
'
t1=$(date +%s)

# 2) packages (skip apt entirely if all already installed)
$R "
set -e
missing=''
for p in $PKGS; do dpkg -s \$p 2>/dev/null | grep -q '^Status: install ok installed' || missing=\"\$missing \$p\"; done
if [ -z \"\$missing\" ]; then echo 'pkgs already installed'; exit 0; fi
echo \"installing:\$missing\"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q --no-install-recommends \$missing
apt-get clean
"
t2=$(date +%s)

# 3) systemctl shim (T285/T295): same file and path as scripts/install-systemctl-shim.sh.
# Phone rootfs lives on the device, so push the file instead of calling the host installer.
SRC="$PWD/third_party/systemctl-replacement/systemctl3.py"
[ -f "$SRC" ] || scripts/fetch-systemctl-shim.sh
SERIAL=${SERIAL:-${ANDROID_SERIAL:-$(adb get-serialno 2>/dev/null)}}
L=/data/local/tmp/lodos
want=$(sha256sum "$SRC" | awk '{print $1}')
have=$($R 'sha256sum /usr/local/bin/systemctl 2>/dev/null | awk "{print \$1}"' | tr -d '\r' || true)
if [ "$have" != "$want" ]; then
  $R 'test -x /usr/bin/python3 && mkdir -p /usr/local/bin' || { echo "guest has no python3 (PKGS)"; exit 1; }
  adb -s "$SERIAL" push "$SRC" "$L/rootfs/debian/usr/local/bin/systemctl" >/dev/null
  $R 'chmod 755 /usr/local/bin/systemctl'
  echo "systemctl shim installed"
else
  echo "systemctl shim up to date"
fi

# 4) game-mode wrapper + units (T325): idempotent sha256 push, same pattern as step 3.
$R 'mkdir -p /usr/local/bin /etc/systemd/system/lodos-game.target.wants'
for spec in \
  "scripts/guest/lodos-game-run:/usr/local/bin/lodos-game-run:755" \
  "scripts/guest/lodos-game.target:/etc/systemd/system/lodos-game.target:644" \
  "scripts/guest/lodos-game.service:/etc/systemd/system/lodos-game.service:644"; do
  IFS=: read -r src dst mode <<< "$spec"
  want=$(sha256sum "$PWD/$src" | awk '{print $1}')
  have=$($R "sha256sum '$dst' 2>/dev/null | awk '{print \$1}'" | tr -d '\r' || true)
  if [ "$have" != "$want" ]; then
    adb -s "$SERIAL" push "$PWD/$src" "$L/rootfs/debian$dst" >/dev/null
    $R "chmod $mode '$dst'"
    echo "installed $dst"
  else
    echo "$dst up to date"
  fi
done
$R 'ln -sfn /etc/systemd/system/lodos-game.service /etc/systemd/system/lodos-game.target.wants/lodos-game.service'
$R 'printf "lodos\n" > /etc/hostname; rm -f /usr/bin/sudo /usr/bin/pkexec'
adb -s "$SERIAL" push "$PWD/guest/sudo/sudo" "$L/rootfs/debian/usr/local/bin/sudo" >/dev/null
adb -s "$SERIAL" push "$PWD/guest/sudo/sudo" "$L/rootfs/debian/usr/local/bin/pkexec" >/dev/null
$R 'chmod 755 /usr/local/bin/sudo /usr/local/bin/pkexec'
echo "guest-setup done: cfg $((t1-t0))s, pkgs $((t2-t1))s"
