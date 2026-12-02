#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
D=docs/research/reuse-gpu-present.md
[ -s "$D" ] || { echo "no doc"; exit 1; }
r=$(grep -cE '^\|.*github\.com/[^/ ]+/[^/ |)]+' "$D" || true)
[ "$r" -ge 5 ] || { echo "rows with github links: $r <5"; exit 1; }
grep -qE '^VERDICT: \S' "$D" || { echo "no VERDICT"; exit 1; }
grep -qiE 'license' "$D" || { echo "no license column"; exit 1; }
echo PASS
