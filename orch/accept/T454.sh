#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 40m bash scripts/phone-app-smoke.sh 2>&1) || { tail -30 <<<"$O"; echo "smoke failed"; exit 1; }
grep -E '^(APP_OK|APP_FAIL|FAIL_|OK_)' <<<"$O" | head -40
# coord 12-07: apps being removed (T456 / T461) do not count
SKIP='org\.gtk\.|org\.kde\.krita|org\.gnome\.(Calculator|clocks|Epiphany|TextEditor)|foot'
f=$(grep -E '^FAIL_' <<<"$O" | grep -vE "^FAIL_($SKIP)" || true)
[ -z "$f" ] || { echo "apps failing: $f"; exit 1; }
for a in org.gnome.Settings org.gnome.Nautilus org.gnome.Console org.lodos.GameCenter; do grep -q "^OK_$a" <<<"$O" || { echo "$a not OK"; exit 1; }; done
echo PASS
