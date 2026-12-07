#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 40m bash scripts/phone-app-smoke.sh 2>&1) || { tail -30 <<<"$O"; echo "smoke failed"; exit 1; }
grep -E '^(APP_OK|APP_FAIL|FAIL_)' <<<"$O" | head -40
ok=$(grep -oP '^APP_OK=\K[0-9]+' <<<"$O" | tail -1); f=$(grep -oP '^APP_FAIL=\K[0-9]+' <<<"$O" | tail -1)
[ -n "$ok" ] && [ "$ok" -ge 10 ] || { echo "too few apps tested: ${ok:-none}"; exit 1; }
[ "$f" = 0 ] || { echo "apps failing: $f"; exit 1; }
for a in org.gnome.Settings org.gnome.Calculator; do grep -q "^OK_$a" <<<"$O" || { echo "$a not OK"; exit 1; }; done
echo PASS
