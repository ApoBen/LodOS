#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
[ -n "${TABLET_SERIAL:-}" ] || { echo "no TABLET_SERIAL"; exit 1; }
O=$(TABLET_SERIAL=$TABLET_SERIAL timeout 30m bash scripts/tablet-ahb-selftest.sh 2>&1) || { tail -30 <<<"$O"; echo "script rc!=0"; exit 1; }
grep -E '^AHB_IMPORT_' <<<"$O" || true
L=$(grep -E '^AHB_IMPORT_OK px=[0-9]+,[0-9]+,[0-9]+,[0-9]+' <<<"$O" | tail -1)
[ -n "$L" ] || { echo "no AHB_IMPORT_OK"; tail -20 <<<"$O"; exit 1; }
IFS=, read r g b a <<<"$(sed -E 's/.*px=//' <<<"$L")"
[ "$r" -ge 200 ] && [ "$g" -le 40 ] && [ "$b" -le 40 ] || { echo "pixel not red: $L"; exit 1; }
grep -q 'import_ahb' native/lodos-wl/src/bin/ahb_selftest.rs 2>/dev/null || grep -rq 'import_ahb' native/lodos-wl/examples 2>/dev/null || { echo "selftest does not call import_ahb"; exit 1; }
grep -qi 'AHB import runtime' docs/research/zero-copy-display.md
echo PASS
