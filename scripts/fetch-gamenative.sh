#!/usr/bin/env bash
# Fetch pinned GameNative runtime components and LodOS's arm64 glibc guest base; verify sha256 before extraction.
# Usage: scripts/fetch-gamenative.sh (no args; output under build/gamenative/)
# Needs: net
# SPDX-License-Identifier: GPL-3.0-or-later
# Fetch pinned GameNative runtime components and LodOS's arm64 glibc guest base.
# Archives are treated as data and verified before extraction.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/gamenative"
DL="$OUT/downloads"
mkdir -p "$DL"

fetch() {
  local name="$1" url="$2" expected="$3" dest="$DL/$1" actual
  actual="$(sha256sum "$dest" 2>/dev/null | cut -d' ' -f1 || true)"
  if [[ "$actual" != "$expected" ]]; then
    rm -f "$dest" "$dest.part"
    curl -fL --retry 3 --connect-timeout 20 -o "$dest.part" "$url"
    actual="$(sha256sum "$dest.part" | cut -d' ' -f1)"
    if [[ "$actual" != "$expected" ]]; then
      rm -f "$dest.part"
      echo "sha256 mismatch for $name: expected $expected got $actual" >&2
      return 1
    fi
    mv "$dest.part" "$dest"
  fi
  printf '%s  %s\n' "$expected" "$dest" | sha256sum -c --status
}

# These are the bionic flavor packages used by GameNative's Android loader.
# Their upstream manifest IDs and SHA-256 values are recorded in the research doc.
fetch box64-0.4.4.wcp \
  https://downloads.gamenative.app/box64-0.4.4.wcp \
  2114616740833aebe8cf36a8406a3086db973b2fd389a25102f6ff5c4281d653
fetch proton-11.0-3-x86_64-1.wcp \
  https://downloads.gamenative.app/proton-11.0-3-x86_64-1.wcp \
  75beb8f337434318b090cba4608bee8cdaf79edd4ab9c83108a857895fdc4157
fetch dxvk-2.7.1.tzst \
  https://downloads.gamenative.app/dxwrapper/dxvk-2.7.1.tzst \
  0255396bbedeec6d39e2192e2a3f8b2b9c1aa7efdfb5e445782bf10698bc0652
fetch imagefs_bionic.txz \
  https://downloads.gamenative.app/imagefs_bionic.txz \
  368db62bfc58b72c97e5169bda9aa64d4246f07964c447e27c79a065e7e9c48b
fetch proton-9.0-arm64ec.txz \
  https://downloads.gamenative.app/proton-9.0-arm64ec.txz \
  dbdc09e09fb92420b60a3ce5c87ca23fee6021691b92281019fe55c25f49bc57
fetch proton-9.0-arm64ec_container_pattern.tzst \
  https://downloads.gamenative.app/container_files/proton-9.0-arm64ec_container_pattern.tzst \
  9826ac61405f641ca8326335208c3e1ed5cec107f4b0354f813825ec398b841b

mkdir -p "$OUT/box64" "$OUT/wine-x86_64" "$OUT/wine-arm64ec" "$OUT/container-pattern-arm64ec" "$OUT/dxvk"
xz -dc "$DL/box64-0.4.4.wcp" | tar --no-same-owner --no-same-permissions -xf - -C "$OUT/box64"
zstd -dc "$DL/proton-11.0-3-x86_64-1.wcp" | tar --no-same-owner --no-same-permissions -xf - -C "$OUT/wine-x86_64"
tar -xJf "$DL/proton-9.0-arm64ec.txz" -C "$OUT/wine-arm64ec"
zstd -dc "$DL/proton-9.0-arm64ec_container_pattern.tzst" | tar --no-same-owner --no-same-permissions -xf - -C "$OUT/container-pattern-arm64ec"
zstd -dc "$DL/dxvk-2.7.1.tzst" | tar --no-same-owner --no-same-permissions -xf - -C "$OUT/dxvk"
chmod 755 "$OUT/box64/box64"
rm -rf "$OUT/imagefs-bionic"
mkdir -p "$OUT/imagefs-bionic"
tar -xJf "$DL/imagefs_bionic.txz" -C "$OUT/imagefs-bionic"

[[ -f "$OUT/box64/box64" ]] || { echo "Box64 payload missing" >&2; exit 1; }
[[ -f "$OUT/wine-x86_64/bin/wine" ]] || { echo "Wine payload missing" >&2; exit 1; }

# Existing repository fetcher supplies the supported Debian arm64 glibc guest base.
bash "$ROOT/scripts/fetch-rootfs.sh" arm64
cp -f "$ROOT/build/rootfs/debian-trixie-arm64.tar.xz" "$OUT/debian-trixie-arm64.tar.xz"
ROOTFS_SHA="$(sha256sum "$OUT/debian-trixie-arm64.tar.xz" | cut -d' ' -f1)"
printf '%s  %s\n' "$ROOTFS_SHA" "$OUT/debian-trixie-arm64.tar.xz" > "$OUT/debian-trixie-arm64.tar.xz.sha256"

cat > "$OUT/SHA256SUMS" <<EOF
$ROOTFS_SHA  debian-trixie-arm64.tar.xz
368db62bfc58b72c97e5169bda9aa64d4246f07964c447e27c79a065e7e9c48b  downloads/imagefs_bionic.txz
dbdc09e09fb92420b60a3ce5c87ca23fee6021691b92281019fe55c25f49bc57  downloads/proton-9.0-arm64ec.txz
9826ac61405f641ca8326335208c3e1ed5cec107f4b0354f813825ec398b841b  downloads/proton-9.0-arm64ec_container_pattern.tzst
2114616740833aebe8cf36a8406a3086db973b2fd389a25102f6ff5c4281d653  downloads/box64-0.4.4.wcp
75beb8f337434318b090cba4608bee8cdaf79edd4ab9c83108a857895fdc4157  downloads/proton-11.0-3-x86_64-1.wcp
0255396bbedeec6d39e2192e2a3f8b2b9c1aa7efdfb5e445782bf10698bc0652  downloads/dxvk-2.7.1.tzst
EOF

echo "GameNative runtime staged at $OUT"
