#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
B=docs/BUILDING.md; C=CONTRIBUTING.md; [ -f $B ] && [ -f $C ] || { echo missing; exit 1; }
[ $(wc -l < $B) -ge 250 ] && [ $(wc -l < $C) -ge 120 ] || { echo short; exit 1; }
for h in Prerequisites "Quick start" "Android app" "Native libraries" "Rust components" "Guest rootfs" "GPU drivers" "Running on a device" Troubleshooting; do grep -q "^## $h" $B || { echo "no $h"; exit 1; }; done
bad=0; for p in $(cat $B $C | grep -oE '`[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+`' | tr -d '`' | sort -u); do [ -e "$p" ] || { echo "missing path $p"; bad=1; }; done; [ $bad = 0 ]
n=$(grep -oE 'scripts/[A-Za-z0-9_./-]+\.sh' $B | sort -u | wc -l); [ $n -ge 8 ] || { echo "few scripts $n"; exit 1; }
grep -q selftest $C && grep -qi spdx $C && grep -qi upstream $C || { echo "contrib content"; exit 1; }
grep -q BUILDING.md README.md && grep -q CONTRIBUTING.md README.md || { echo links; exit 1; }
echo PASS
