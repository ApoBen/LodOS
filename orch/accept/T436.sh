#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
[ -s docs/screens/T436-vpad.png ] || { echo "no vpad screenshot"; exit 1; }
O=$(timeout 20m bash scripts/phone-input-test.sh 2>&1) || { tail -30 <<<"$O"; echo "script failed"; exit 1; }
tail -8 <<<"$O"
grep -qx 'GAMEPAD_SEEN_BY_WINE=1' <<<"$O" || { echo "wine did not see gamepad"; exit 1; }
grep -qx 'POINTER_CLICK=1' <<<"$O" || { echo "tap did not reach X11 window"; exit 1; }
grep -qE '^GAMEPAD_SOURCE=(injected|physical)$' <<<"$O" || { echo "no GAMEPAD_SOURCE"; exit 1; }
echo PASS
