#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
# T503: sets the version used when HEAD has no vX.Y.Z tag (gradle reads VERSION).
# Usage: scripts/bump-version.sh <X.Y.Z[-alpha.N]>
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:?usage: scripts/bump-version.sh <X.Y.Z[-alpha.N]>}"
if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
    echo "invalid version: $version" >&2
    exit 1
fi
printf '%s\n' "$version" > VERSION
echo "VERSION -> $version (tag the commit v$version to override for a build)"
