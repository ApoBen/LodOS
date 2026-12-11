#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=docs/research/steam-qr-cm-timeout.md
[ -f "$f" ] || { echo "no $f"; exit 1; }
for s in SEARCHED FINDINGS; do grep -q "$s" "$f" || { echo "missing $s"; exit 1; }; done
grep -Eq '^VERDICT: (bump|patch|app-side) .{20,}' "$f" || { echo "no VERDICT line"; exit 1; }
[ "$(grep -Eoc 'github\.com/[^ )]+' "$f")" -ge 2 ] || { echo "need >=2 github refs"; exit 1; }
echo PASS
