#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# Fetch the pinned docker-systemctl-replacement single-file script into
# third_party/systemctl-replacement/ (T285). Vendored copy is normally present;
# this recovers/refreshes it. usage: scripts/fetch-systemctl-shim.sh [--force]
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="$ROOT/third_party/systemctl-replacement"
PIN=15a2509551306789afbba32a47360365355a9bc4
SHA=57f9cdb22493bc74b06e125230c2009967bf6d16a7d52913fa7e9cf2e5c920de
BASE="https://raw.githubusercontent.com/gdraheim/docker-systemctl-replacement/$PIN"

[ "${1:-}" = --force ] && FORCE=1 || FORCE=0

mkdir -p "$DEST"
if [ -f "$DEST/systemctl3.py" ] && [ "$FORCE" != 1 ]; then
  echo "$SHA  $DEST/systemctl3.py" | sha256sum -c --status && { echo "up to date"; exit 0; }
fi

tmp="$DEST/systemctl3.py.part"
curl -fsSL --retry 3 --connect-timeout 20 -o "$tmp" "$BASE/files/docker/systemctl3.py"
echo "$SHA  $tmp" | sha256sum -c --status || { rm -f "$tmp"; echo "checksum mismatch" >&2; exit 1; }
mv -f "$tmp" "$DEST/systemctl3.py"
[ -f "$DEST/LICENSE" ] || curl -fsSL --retry 3 --connect-timeout 20 -o "$DEST/LICENSE" "$BASE/EUPL-LICENSE.md"
echo "fetched pin $PIN -> $DEST/systemctl3.py"
