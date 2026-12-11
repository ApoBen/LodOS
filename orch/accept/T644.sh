#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=docs/research/video-rb-swap.md
[ -f "$f" ] || { echo "no $f"; exit 1; }
for s in SEARCHED FINDINGS; do grep -q "$s" "$f" || { echo "missing $s"; exit 1; }; done
grep -Eq '^VERDICT: .{20,}' "$f" || { echo "no VERDICT"; exit 1; }
grep -Eq '[A-Za-z0-9_/.-]+\.(kt|java|c|cpp|h):[0-9]+' "$f" || { echo "need file:line refs"; exit 1; }
echo PASS
