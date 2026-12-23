#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Builds the rootfs archive with the desktop already installed: base Debian archive + the app's own install steps
# (exported by DesktopProvisionerTest), run on the PC in proot; arm64 through qemu-user. No root needed.
# The app runs the same steps after unpacking; they find everything installed and need no network.
# Usage: scripts/make-desktop-rootfs.sh [--arch arm64|x86_64]
# Output: build/release/debian-trixie-<arch>-desktop.tar.zst and DESKTOP_ROOTFS sha256=... size=...
# Needs: pc, network, 4 GB; arm64: build/qemu/usr/bin/qemu-aarch64 (Debian package qemu-user, static)
set -euo pipefail
cd "$(dirname "$0")/.."; ROOT=$PWD
source orch/env.sh
ARCH=arm64; [[ "${1:-}" == --arch ]] && ARCH=$2
case $ARCH in
  arm64) SRC=debian-trixie-arm64; Q=(-q "$ROOT/build/qemu/usr/bin/qemu-aarch64"); [[ -x ${Q[1]} ]] || { echo "missing ${Q[1]}" >&2; exit 2; };;
  x86_64) SRC=debian-trixie-amd64; Q=();;
  *) echo "usage: $0 [--arch arm64|x86_64]" >&2; exit 2;;
esac
PROOT=$ROOT/build/proot/x86_64/proot; [[ -x $PROOT ]] || bash scripts/build-proot-pc.sh
bash scripts/fetch-rootfs.sh "${SRC##*-}"
W=$(mktemp -d "$ROOT/build/desktop-rootfs.XXXXXX"); R=$W/rootfs; LOGS=$ROOT/build/desktop-rootfs-logs-$ARCH; mkdir -p "$R" "$W/steps" "$W/tmp" "$W/shm" "$LOGS"
trap 'chmod -R u+rwX "$W"; rm -rf "$W"' EXIT
tar -C "$R" --no-same-owner --exclude='./dev/*' -xJf "build/rootfs/$SRC.tar.xz"
(cd android && LODOS_PROVISION_OUT="$W/steps" ./gradlew --console=plain -q -PskipNative=true :app:testDebugUnitTest --rerun --tests '*DesktopProvisionerTest')

# no --link2symlink: the PC has real hard links, and link tokens must not get into the archive
guest() {
  PROOT_TMP_DIR=$W/tmp "$PROOT" "${Q[@]}" -0 -r "$R" --kill-on-exit --sysvipc -b /dev -b "$W/shm:/dev/shm" -b /proc -b /sys -w /root \
    /usr/bin/env -i HOME=/root USER=root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin LANG=C.UTF-8 "$@"
}
for s in "$W"/steps/*.sh; do
  n=$(basename "$s" .sh); t0=$SECONDS
  # an optional step may fail on a phone; an archive without it is a build error
  timeout 1800 bash -c "$(declare -f guest); $(declare -p Q PROOT R W); guest /bin/sh -c \"\$(cat '$s')\"" > "$LOGS/$n.log" 2>&1 || { tail -n 20 "$LOGS/$n.log" >&2; echo "step $n failed" >&2; exit 1; }
  echo "step $n $((SECONDS - t0))s"
done
# Flathub is a default remote of the desktop user
install -Dm644 scripts/guest/flathub.flatpakrepo "$R/usr/share/lodos/flathub.flatpakrepo"
guest HOME=/home/lodos USER=lodos flatpak --user remote-add --if-not-exists flathub /usr/share/lodos/flathub.flatpakrepo > "$LOGS/flathub.log" 2>&1 || { cat "$LOGS/flathub.log" >&2; exit 1; }
grep -q 'dl.flathub.org' "$R/home/lodos/.local/share/flatpak/repo/config" || { echo "flathub remote missing" >&2; exit 1; }
for f in usr/bin/phoc usr/bin/flatpak usr/libexec/phosh usr/bin/squeekboard usr/bin/nautilus usr/share/X11/xkb var/lib/lodos/session-services.v3 usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf var/lib/lodos/desktop-apps.stamp var/lib/lodos/replacement-apps.v1; do
  [[ -e $R/$f || -L $R/$f ]] || { echo "missing /$f" >&2; exit 1; }
done
[[ -z "$(guest dpkg --audit)" ]] || { echo "dpkg --audit reports broken packages" >&2; exit 1; }
guest dpkg-query -W -f '${Package} ${Version}\n' > "$ROOT/build/release/debian-trixie-$ARCH-desktop.packages.txt"

# nothing that belongs to one machine: ids, resolver, keys, caches, logs
rm -rf "$R"/var/lib/apt/lists/* "$R"/var/cache/apt/*.bin "$R"/var/cache/debconf/*-old "$R"/tmp/* "$R"/run/* "$R"/root/.cache "$R"/var/log/apt "$R"/var/log/dpkg.log "$R"/var/log/alternatives.log
: > "$R/etc/machine-id"; rm -f "$R/var/lib/dbus/machine-id" "$R/etc/resolv.conf" "$R"/etc/ssh/ssh_host_* "$R"/etc/ssl/private/ssl-cert-snakeoil.key
if grep -rIlF -e "$ROOT" -e "/home/$(id -un)/" "$R/etc" "$R/var/lib" "$R/home" 2>/dev/null | head -5 | grep .; then echo "build machine paths in the archive" >&2; exit 1; fi
chmod -R u+rwX "$R"
OUT=build/release/debian-trixie-$ARCH-desktop.tar.zst
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime='UTC 2020-01-01' --format=gnu -C "$R" -cf - . | zstd -q -19 -T6 -f -o "$OUT.part"
mv -f "$OUT.part" "$OUT"
echo "DESKTOP_ROOTFS arch=$ARCH sha256=$(sha256sum "$OUT" | cut -d' ' -f1) size=$(stat -c %s "$OUT")"
