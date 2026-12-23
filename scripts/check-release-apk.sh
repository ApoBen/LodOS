#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Fails when an APK lacks a part that Gradle leaves out silently if it was not built (GPU drivers, patched wlroots,
# native libraries, licence texts). With --rootfs, also checks that the archives match the manifest in the APK.
# Usage: scripts/check-release-apk.sh <apk> [--rootfs <dir with debian-trixie-*.tar.gz>]
# Needs: pc
set -euo pipefail
apk=${1:?usage: $0 <apk> [--rootfs <dir>]}
list=$(unzip -Z1 "$apk")
missing=0
need() { grep -qx "$1" <<<"$list" || { echo "MISSING $1  ($2)"; missing=1; }; }
for l in proot proot_loader tawcroot lodos_wl lodos_wl_bin lodos_rootfs lodos_init lodos_systemctl lodos_elogind_shim \
         lodos_audio_jni shmfill evshim gndownload termux; do
  need "lib/arm64-v8a/lib$l.so" "scripts/stage-jnilibs.sh or Gradle"
done
need lib/arm64-v8a/libvulkan_freedreno.so "Turnip: scripts/build-turnip-android.sh"
need assets/turnip-lodos/libvulkan_freedreno.so "Turnip for the desktop: scripts/build-turnip-glibc.sh"
need assets/panvk/libvulkan_panfrost.so "PanVK: scripts/build-panvk-kbase-glibc.sh"
need assets/panvk/manifest.txt "PanVK: scripts/build-panvk-kbase-glibc.sh"
need assets/wlr-lodos/libwlroots-0.18.so "scripts/build-wlroots-glibc.sh"
python3 - "$apk" <<'PY' || missing=1
import sys, zipfile
z, n = zipfile.ZipFile(sys.argv[1]), "assets/wlr-lodos/libwlroots-0.18.so"
if n in z.namelist() and b"LODOS_WL_HOST_ROTATES" not in z.read(n): sys.exit("OLD " + n + "  (without patch 0009: scripts/build-wlroots-glibc.sh)")
PY
need assets/mesa-lodos/libEGL.so.1 "scripts/build-mesa-lodos-glibc.sh"
need assets/mesa-lodos/libGLESv2.so.2 "scripts/build-mesa-lodos-glibc.sh"
need assets/mesa-lodos/libgallium-26.2.5.so "scripts/build-mesa-lodos-glibc.sh"
need assets/systemd-user-shim "build/systemd-user-shim-aarch64"
need assets/lodos-session-services "scripts/guest"
need assets/rootfs-manifest.json "android/app/src/main/assets"
need assets/licenses/LGPL-3.0.txt "LICENSES"
need assets/licenses/gbe_fork-NOTICE.md "LICENSES"
need assets/licenses/panvk-kbase-NOTICE.md "LICENSES"
need assets/licenses/mesa-turnip-NOTICE.md "LICENSES"
# Android shows its own "page size" warning over the app when a library is not aligned to 16 KB
python3 - "$apk" <<'PY' || missing=1
import struct, sys, zipfile
bad = 0
with zipfile.ZipFile(sys.argv[1]) as z:
    for name in z.namelist():
        if not (name.startswith("lib/arm64-v8a/") and name.endswith(".so")): continue
        d = z.read(name)
        if d[:5] != b"\x7fELF\x02": continue
        off, size, count = struct.unpack_from("<Q", d, 32)[0], *struct.unpack_from("<HH", d, 54)
        aligns = [struct.unpack_from("<Q", d, off + i * size + 48)[0] for i in range(count) if struct.unpack_from("<I", d, off + i * size)[0] == 1]
        if aligns and min(aligns) < 16384: print(f"NOT 16 KB ALIGNED {name}"); bad = 1
sys.exit(bad)
PY
if [[ "${2:-}" == --rootfs ]]; then
  while read -r arch file sha; do
    [[ -f "$3/$file" ]] || { echo "MISSING rootfs archive $file"; missing=1; continue; }
    [[ "$(sha256sum "$3/$file" | cut -d' ' -f1)" == "$sha" ]] || { echo "MISMATCH $arch archive and manifest"; missing=1; }
  done < <(unzip -p "$apk" assets/rootfs-manifest.json | python3 -c '
import json, sys
for a, e in json.load(sys.stdin).items(): print(a, e["url"].rsplit("/", 1)[1], e["sha256"])')
fi
((missing == 0)) && echo "RELEASE_APK_OK" || { echo "RELEASE_APK_FAIL"; exit 1; }
