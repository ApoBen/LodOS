#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
f=docs/research/tawc-epiphany-nowindow.md
test -s "$f"
grep -qE '^VERDICT=(reuse:|hypothesis:)' "$f"
grep -qi 'searched' "$f"
