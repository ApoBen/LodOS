#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
D=docs/research/app-startup-pc.md
grep -q '^## Nautilus 7s (T333)' $D || { echo "no T333 section"; exit 1; }
S=$(sed -n '/^## Nautilus 7s (T333)/,/^## /p' $D)
grep -qE '^ROOT_CAUSE: .{15,}' <<<"$S" || { echo "no ROOT_CAUSE"; exit 1; }
grep -qE '^FIX: .{4,}' <<<"$S" || { echo "no FIX"; exit 1; }
O=$(timeout 60m bash scripts/pc-app-matrix.sh 2>&1) || { tail -40 <<<"$O"; echo "matrix rc!=0"; exit 1; }
grep -E '^APP=' <<<"$O"
! grep -qP '^APP=\S+ STATUS=(MISSING|CRASH|NO_WINDOW)' <<<"$O" || { echo "app regression"; exit 1; }
C=$(grep -oP '^APP=nautilus STATUS=OK COLD_MS=\K[0-9]+' <<<"$O") || { echo "nautilus not OK"; exit 1; }
echo "nautilus cold=$C"
if grep -qE '^FIX: NONE' <<<"$S"; then
  [ $(grep -c '' <<<"$S") -ge 12 ] || { echo "FIX NONE needs evidence block"; exit 1; }
else
  [ "$C" -lt 2500 ] || { echo "nautilus still slow: $C ms"; exit 1; }
fi
echo PASS
