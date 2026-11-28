#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Package the PanVK GPU driver as a versioned tarball + manifest (T205).
# Usage: scripts/package-gpu-driver.sh [SRC_DIR]
#   SRC_DIR: directory containing libvulkan_panfrost.so and panfrost_icd.aarch64.json
#            (default: build/panvk-jim-glibc)
# Output:   build/dist/panvk-g7xx-<shortsha>.tar.gz  (deterministic, byte-identical on rerun)
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC="${1:-$ROOT/build/panvk-jim-glibc}"
DIST="$ROOT/build/dist"

LIB="$SRC/libvulkan_panfrost.so"
ICD_SRC="$SRC/panfrost_icd.aarch64.json"

# Upstream source info (JimVulkan/mali-panvk)
SOURCE_REPO="JimVulkan/mali-panvk"
SOURCE_COMMIT="58f2c55854bd48b18df756edb11f187af9cd2fde"
# Try to read actual commit from cloned tree if available
UPSTREAM_DIR="$ROOT/third_party/src/mali-panvk"
if [ -d "$UPSTREAM_DIR/.git" ]; then
    SOURCE_COMMIT=$(git -C "$UPSTREAM_DIR" rev-parse HEAD 2>/dev/null || echo "$SOURCE_COMMIT")
fi

# Validate inputs
[ -f "$LIB" ] || { echo "error: $LIB not found" >&2; exit 1; }
[ -f "$ICD_SRC" ] || { echo "error: $ICD_SRC not found" >&2; exit 1; }

# Compute sha256 of the .so
LIB_SHA256=$(sha256sum "$LIB" | cut -d' ' -f1)
LIB_SIZE=$(stat -c '%s' "$LIB")
SHORTSHA="${LIB_SHA256:0:12}"

TARBALL="$DIST/panvk-g7xx-${SHORTSHA}.tar.gz"

# Stage in a temp dir
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/panvk/LICENSES"

# Copy library
cp "$LIB" "$STAGE/panvk/libvulkan_panfrost.so"

# Rewrite ICD JSON: library_path -> relative
python3 -I -c '
import json, sys
with open(sys.argv[1]) as f:
    icd = json.load(f)
icd["ICD"]["library_path"] = "./libvulkan_panfrost.so"
with open(sys.argv[2], "w") as f:
    json.dump(icd, f, indent=2, sort_keys=True)
    f.write("\n")
' "$ICD_SRC" "$STAGE/panvk/panfrost_icd.aarch64.json"

# Write manifest.json (sorted keys, deterministic)
python3 -I -c '
import json, sys
m = {
    "name": "panvk-g7xx",
    "lib_sha256": sys.argv[1],
    "lib_size": int(sys.argv[2]),
    "source_repo": sys.argv[3],
    "source_commit": sys.argv[4],
    "license": "MIT",
    "arch": "aarch64-linux-gnu"
}
with open(sys.argv[5], "w") as f:
    json.dump(m, f, indent=2, sort_keys=True)
    f.write("\n")
' "$LIB_SHA256" "$LIB_SIZE" "$SOURCE_REPO" "$SOURCE_COMMIT" "$STAGE/panvk/manifest.json"

# Copy license texts
UPSTREAM_LICENSE="$UPSTREAM_DIR/LICENSE"
UPSTREAM_LICENSES_DIR="$UPSTREAM_DIR/LICENSES"
if [ -f "$UPSTREAM_LICENSE" ]; then
    cp "$UPSTREAM_LICENSE" "$STAGE/panvk/LICENSES/LICENSE"
fi
if [ -d "$UPSTREAM_LICENSES_DIR" ]; then
    # Copy the MIT license text (primary license for PanVK/Mesa)
    for f in MIT.txt; do
        [ -f "$UPSTREAM_LICENSES_DIR/$f" ] && cp "$UPSTREAM_LICENSES_DIR/$f" "$STAGE/panvk/LICENSES/$f"
    done
fi
# Fallback: if no license files found from upstream, write the MIT text from THIRD_PARTY.md
if [ ! -f "$STAGE/panvk/LICENSES/LICENSE" ]; then
    cat > "$STAGE/panvk/LICENSES/LICENSE" <<'EOF'
MIT License

Copyright (c) 2026 JimVulkan
Copyright (c) The Mesa 3D Graphics Library authors, as listed in each source file

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
EOF
fi

# Build deterministic tarball
mkdir -p "$DIST"
# Remove any old tarball with different hash
rm -f "$DIST"/panvk-g7xx-*.tar.gz
tar --create \
    --sort=name \
    --owner=0 --group=0 \
    --mtime='@0' \
    --directory="$STAGE" \
    panvk \
  | gzip -n > "$TARBALL"

echo "packaged: $TARBALL"
echo "lib_sha256: $LIB_SHA256"
echo "lib_size: $LIB_SIZE"
