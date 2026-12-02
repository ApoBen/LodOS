#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
grep -qE 'tawcroot.*-i|-i[^a-z]*\$\{?APP_UID' scripts/pc-app-matrix.sh || { echo "matrix does not pass -i"; exit 1; }
S=$(sed -n '/^## T367 tawcroot uid1000 matrix/,/^## T[0-9]/p' docs/research/app-startup-pc.md)
[ -n "$S" ] || { echo "no section"; exit 1; }
[ "$(grep -cE 'RUNNER=tawcroot.*APP=.*STATUS=OK.*COLD_MS=[0-9]+' <<<"$S")" -ge 10 ] || { echo "<10 OK tawcroot rows"; exit 1; }
N=$(grep -oE 'nautilus_cold_ms=[0-9]+' <<<"$S" | head -1 | cut -d= -f2); [ -n "$N" ] && [ "$N" -lt 3000 ] || { echo "nautilus cold $N >= 3000 (identity not applied?)"; exit 1; }
grep -qE '^VERDICT=(tawcroot-faster|tawcroot-equal|proot-stays): .{15,}' <<<"$S" || { echo "no VERDICT"; exit 1; }
echo PASS
