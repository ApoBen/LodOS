#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Build a deterministic Debian trixie rootfs release archive and manifest.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ARCH=arm64
URL_BASE=https://example.invalid/lodos
OUT="$ROOT/build/release"
VARIANT=full

usage() {
  echo "usage: $0 [--arch arm64|x86_64] [--variant full|lite] [--url-base URL] [--out DIR]" >&2
  exit 2
}
while (($#)); do
  case "$1" in
    --arch) (($# >= 2)) || usage; ARCH=$2; shift 2 ;;
    --variant) (($# >= 2)) || usage; VARIANT=$2; shift 2 ;;
    --url-base) (($# >= 2)) || usage; URL_BASE=${2%/}; shift 2 ;;
    --out) (($# >= 2)) || usage; OUT=$2; shift 2 ;;
    -h|--help) usage ;;
    *) usage ;;
  esac
done
case "$ARCH" in
  arm64) FETCH_ARCH=arm64 ;;
  x86_64) FETCH_ARCH=amd64 ;;
  *) echo "unsupported arch: $ARCH (arm64|x86_64)" >&2; exit 2 ;;
esac
case "$VARIANT" in
  full|lite) ;;
  *) echo "unsupported variant: $VARIANT (full|lite)" >&2; exit 2 ;;
esac
[[ "$OUT" = /* ]] || OUT="$ROOT/$OUT"
NAME="debian-trixie-$ARCH"
[[ "$VARIANT" == full ]] || NAME+="-lite"
SOURCE="$ROOT/build/rootfs/debian-trixie-$FETCH_ARCH.tar.xz"
DEST="$OUT/$NAME.tar.gz"
mkdir -p "$OUT"

# fetch-rootfs reuses a valid cached download and verifies it before returning.
bash "$ROOT/scripts/fetch-rootfs.sh" "$FETCH_ARCH"
[[ -s "$SOURCE" ]] || { echo "missing fetched rootfs: $SOURCE" >&2; exit 1; }

# Repack to a stable gzip stream. GNU tar's sort/ownership/time options normalize
# metadata; gzip -n omits the source filename and timestamp from the header.
STAGE=$(mktemp -d "$OUT/.rootfs-stage.XXXXXX")
VERIFY=$(mktemp -d "$OUT/.rootfs-verify.XXXXXX")
TMP="$DEST.part"
cleanup() { rm -rf "$STAGE" "$VERIFY" "$TMP"; }
trap cleanup EXIT
tar -xJf "$SOURCE" -C "$STAGE"
if [[ "$VARIANT" == lite ]]; then
  ROOTFS="$STAGE"
  for dir in usr/share/doc usr/share/man usr/share/info var/cache/apt var/lib/apt/lists; do
    [[ ! -d "$ROOTFS/$dir" ]] || find "$ROOTFS/$dir" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
  done
  if [[ -d "$ROOTFS/usr/share/locale" ]]; then
    find "$ROOTFS/usr/share/locale" -mindepth 1 -maxdepth 1 \
      ! -name 'en*' ! -name 'C*' -exec rm -rf -- {} +
  fi
  # Keep the requested transliteration tables, removing other i18n locale data.
  I18N="$ROOTFS/usr/share/i18n/locales"
  if [[ -d "$I18N" ]]; then
    find "$I18N" -type f \
      ! -path '*/en_US/C/i18n*/iso14651_t1*/translit_*' -delete
  fi
  rm -rf -- "$ROOTFS/usr/share/lintian" "$ROOTFS/usr/share/linda"
  mkdir -p "$ROOTFS/etc/dpkg/dpkg.cfg.d"
  cat > "$ROOTFS/etc/dpkg/dpkg.cfg.d/01-lodos-lite" <<'EOF'
# Keep future apt installs compact while retaining copyright notices and English locales.
path-exclude=/usr/share/doc/*
path-include=/usr/share/doc/*/copyright
path-exclude=/usr/share/man/*
path-exclude=/usr/share/info/*
path-exclude=/usr/share/locale/*
path-include=/usr/share/locale/en*
path-include=/usr/share/locale/C*
EOF
fi
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime='UTC 2020-01-01' \
  --format=gnu -C "$STAGE" -cf - . | gzip -n -9 > "$TMP"
mv -f "$TMP" "$DEST"

SHA=$(sha256sum "$DEST" | awk '{print $1}')
SIZE=$(stat -c %s "$DEST")
MANIFEST_KEY="$ARCH"
[[ "$VARIANT" == full ]] || MANIFEST_KEY+="-lite"
python3 - "$MANIFEST_KEY" "$URL_BASE/$NAME.tar.gz" "$SHA" "$SIZE" "$OUT/rootfs-manifest.json" <<'PY'
import json, os, sys, tempfile
key, url, sha, size, path = sys.argv[1:]
data = {}
try:
    with open(path) as f:
        data = json.load(f)
except FileNotFoundError:
    pass
data[key] = {"url": url, "sha256": sha, "version": f"debian-trixie-{key}", "size": int(size)}
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".rootfs-manifest.")
with os.fdopen(fd, "w") as f:
    json.dump(data, f, sort_keys=True, indent=2)
    f.write("\n")
os.replace(tmp, path)
PY

cargo build --release --manifest-path "$ROOT/native/lodos-rootfs/Cargo.toml" --bin lodos-rootfs
CLI="$ROOT/native/lodos-rootfs/target/release/lodos-rootfs"
START=$(date +%s%3N)
"$CLI" extract "$DEST" "$VERIFY/rootfs"
[[ "$(. "$VERIFY/rootfs/etc/os-release"; echo "$VERSION_CODENAME")" == trixie ]]
[[ -e "$VERIFY/rootfs/bin/sh" ]]
END=$(date +%s%3N)
echo "extract ok $((END-START))ms"
