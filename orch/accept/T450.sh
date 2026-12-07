#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
[ -s docs/research/rootfs-size.md ] || { echo "no doc"; exit 1; }
O=$(grep -E '^(SIZE_BEFORE_MB|SIZE_AFTER_MB|ARCHIVE_MB|SMOKE_OK)=' orch/logs/T450-slim.out 2>/dev/null) || O=""
[ -n "$O" ] || { echo "run: bash scripts/rootfs-slim.sh <copy> | tee orch/logs/T450-slim.out"; exit 1; }
echo "$O"
b=$(grep -oP '^SIZE_BEFORE_MB=\K[0-9]+' <<<"$O"); a=$(grep -oP '^SIZE_AFTER_MB=\K[0-9]+' <<<"$O")
grep -qx 'SMOKE_OK=1' <<<"$O" || { echo "smoke failed"; exit 1; }
[ -n "$a" ] && [ -n "$b" ] && [ "$b" -gt 1000 ] && [ $((a*100/b)) -le 70 ] || { echo "need >=30% cut ($b -> $a)"; exit 1; }
bash -n scripts/rootfs-slim.sh
echo PASS
