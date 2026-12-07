#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 30m bash scripts/phone-krita.sh 2>&1) || { tail -30 <<<"$O"; echo "script failed"; exit 1; }
tail -8 <<<"$O"
grep -qE '^KRITA_VER=[0-9]' <<<"$O" || { echo "no KRITA_VER"; exit 1; }
grep -qE '^LAUNCH_MS=[0-9]+$' <<<"$O" || { echo "no LAUNCH_MS"; exit 1; }
grep -qx 'STROKE_DRAWN=1' <<<"$O" || { echo "stroke not drawn"; exit 1; }
grep -qE '^UI_SCALE_OK=[01]$' <<<"$O" || { echo "no UI_SCALE_OK"; exit 1; }
[ -s docs/screens/T438-krita.png ] || { echo "no screenshot"; exit 1; }
grep -q '^## USABILITY' docs/research/T438-krita.md || { echo "no usability section"; exit 1; }
echo PASS
