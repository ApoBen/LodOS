#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 30m bash scripts/phone-files-check.sh 2>&1) || { tail -30 <<<"$O"; echo "files check failed"; exit 1; }
grep -E '^(NAUTILUS_CONTENT_MS|OPEN_)' <<<"$O"
c=$(grep -oP '^NAUTILUS_CONTENT_MS=\K[0-9]+' <<<"$O" | sort -n | tail -1)
[ -n "$c" ] && [ "$c" -le 1500 ] || { echo "content ${c:-none}ms > 1500"; exit 1; }
for e in mp4 mkv mp3 jpg png pdf txt; do grep -q "^OPEN_$e=ok" <<<"$O" || { echo "open $e fails"; exit 1; }; done
echo PASS
