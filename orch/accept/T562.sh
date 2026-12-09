#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
F=docs/research/T389-frame-breakdown.md
[ -s "$F" ] || { echo "no $F"; exit 1; }
for k in GTK_MS COMP_MS CSF_WAIT_MS FPS; do grep -qE "(^|[ ])$k=[0-9.]+" "$F" || { echo "missing $k"; exit 1; }; done
grep -qE '^VERDICT=.{10,}' "$F" || { echo "no VERDICT"; exit 1; }
echo PASS
