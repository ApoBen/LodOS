#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=docs/research/reuse-smooth-shm-present.md
[ -f "$f" ] || { echo "no doc"; exit 1; }
for k in RECOMMEND_ENV= RECOMMEND_CODE= VERDICT=; do grep -q "^$k" "$f" || { echo "missing $k"; exit 1; }; done
[ "$(grep -cE '^\|.*github\.com|^\| *[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+ *\|' "$f")" -ge 4 ] || { echo "<4 repos"; exit 1; }
echo PASS
