#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 30m bash scripts/phone-steam-load-test.sh 2>&1) || { tail -30 <<<"$O"; echo "load test failed"; exit 1; }
grep -E '^(LOAD_|INGAME_)' <<<"$O"
grep -q '^INGAME_REACHED=1$' <<<"$O" || { echo "did not reach game"; exit 1; }
s=$(grep -oP '^LOAD_INGAME_S=\K[0-9]+' <<<"$O"); [ -n "$s" ] && [ "$s" -le 60 ] || { echo "load too slow: $s"; exit 1; }
echo PASS
