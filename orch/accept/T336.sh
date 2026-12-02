#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
D=docs/research/app-startup-pc.md
grep -q '^## Nautilus stall trace (T336)' $D || { echo "no T336 section"; exit 1; }
S=$(sed -n '/^## Nautilus stall trace (T336)/,/^## [^N]/p' $D)
grep -qP '^PROOT_COLD_MS=\d+' <<<"$S" || { echo "no PROOT_COLD_MS"; exit 1; }
grep -qP 'BWRAP_COLD_MS=\d+' <<<"$S" || { echo "no BWRAP_COLD_MS"; exit 1; }
G=$(grep -oP '^TOP_GAP_MS=\K\d+(?= CALL=\S)' <<<"$S") || { echo "no TOP_GAP_MS/CALL"; exit 1; }
[ "$G" -ge 300 ] || { echo "top gap $G < 300ms: not the stall"; exit 1; }
grep -qE '^ROOT_CAUSE: .{25,}' <<<"$S" || { echo "no ROOT_CAUSE"; exit 1; }
! grep -qiE '^ROOT_CAUSE: .*(not isolated|unisolated|unknown|unclear)' <<<"$S" || { echo "ROOT_CAUSE vague"; exit 1; }
grep -qE '^FIX: .{4,}' <<<"$S" || { echo "no FIX"; exit 1; }
ls tools/strace-gaps.py >/dev/null 2>&1 && { python3 -m py_compile tools/strace-gaps.py || exit 1; }
O=$(timeout 60m bash scripts/pc-app-matrix.sh 2>&1) || { tail -40 <<<"$O"; echo "matrix rc!=0"; exit 1; }
grep -E '^APP=' <<<"$O"
! grep -qP '^APP=\S+ STATUS=(MISSING|CRASH|NO_WINDOW)' <<<"$O" || { echo "app regression"; exit 1; }
echo PASS
