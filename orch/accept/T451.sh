#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 30m bash scripts/phone-app-launch-bench.sh 2>&1) || { tail -30 <<<"$O"; echo "bench failed"; exit 1; }
grep -E '^LAUNCH_' <<<"$O" | tail -20
n=$(grep -oP '^LAUNCH_nautilus_WARM_MS=\K[0-9]+' <<<"$O" | sort -n | head -1); c=$(grep -oP '^LAUNCH_nautilus_COLD_MS=\K[0-9]+' <<<"$O" | sort -n | head -1)
[ -n "$n" ] && [ "$n" -le 3000 ] || { echo "nautilus warm ${n}ms > 3000"; exit 1; }
[ -n "$c" ] && [ "$c" -le 5000 ] || { echo "nautilus cold ${c}ms > 5000"; exit 1; }
for a in gnome-text-editor; do v=$(grep -oP "^LAUNCH_${a}_WARM_MS=\K[0-9]+" <<<"$O" | sort -n | head -1); [ -n "$v" ] && [ "$v" -le 2500 ] || { echo "$a ${v}ms"; exit 1; }; done
echo PASS
