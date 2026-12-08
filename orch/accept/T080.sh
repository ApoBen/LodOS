#!/bin/bash
set -e
f=/mnt/SSD/LodOS/docs/research/P3-lodos-fg-framegen.md
[ -f "$f" ]
for s in Sources Licenses Design 'Mali budget' 'Task split'; do grep -q "^#.*$s" "$f" || { echo "missing section $s"; exit 1; }; done
[ "$(grep -c 'https\?://' "$f")" -ge 5 ]
grep -qi 'MIT' "$f"
[ "$(wc -w < "$f")" -ge 800 ]
echo PASS
