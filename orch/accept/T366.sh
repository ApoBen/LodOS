#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
P=patches/tawc/0003-tawcroot-guest-identity-option.patch
[ -s "$P" ] || { echo "no patch"; exit 1; }
grep -q '0003' patches/tawc/README.md || { echo "README lacks 0003"; exit 1; }
grep -q '0003' scripts/build-tawcroot.sh || grep -q '000\*\|\*.patch' scripts/build-tawcroot.sh || { echo "build script does not apply 0003"; exit 1; }
ARCH=x86_64 scripts/build-tawcroot.sh 2>&1 | grep -q TAWCROOT_BUILT || { echo "build fail"; exit 1; }
T=build/tawcroot/x86_64/tawcroot; R=build/t360-rootfs-a2b
[ -d "$R/usr/bin" ] || { echo "rootfs $R missing"; exit 1; }
U=$(cd / && timeout 30 "$OLDPWD/$T" -i 1000:1000 -r "$OLDPWD/$R" -- /usr/bin/id -u); [ "$U" = 1000 ] || { echo "id -u under -i = $U"; exit 1; }
G=$(cd / && timeout 30 "$OLDPWD/$T" -i 1000:1000 -r "$OLDPWD/$R" -- /usr/bin/id -g); [ "$G" = 1000 ] || { echo "id -g under -i = $G"; exit 1; }
Z=$(cd / && timeout 30 "$OLDPWD/$T" -r "$OLDPWD/$R" -- /usr/bin/id -u); [ "$Z" = 0 ] || { echo "default uid = $Z (want 0)"; exit 1; }
echo PASS
