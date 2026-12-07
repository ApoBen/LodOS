#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 45m bash scripts/phone-reopen-test.sh 2>&1) || { tail -30 <<<"$O"; echo "reopen test failed"; exit 1; }
grep -E '^REOPEN_' <<<"$O"
c=$(grep -oP '^REOPEN_CYCLES=\K[0-9]+' <<<"$O"); b=$(grep -oP '^REOPEN_BLACK=\K[0-9]+' <<<"$O"); m=$(grep -oP '^REOPEN_MAX_MS=\K[0-9]+' <<<"$O")
[ "${c:-0}" -ge 20 ] || { echo "cycles ${c:-0} < 20"; exit 1; }
[ "$b" = 0 ] || { echo "black reopens: $b"; exit 1; }
[ -n "$m" ] && [ "$m" -le 15000 ] || { echo "max reopen ${m}ms > 15000"; exit 1; }
echo PASS
