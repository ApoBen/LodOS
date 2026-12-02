#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 40m bash scripts/phone-gpu-ladder.sh 2>&1) || { tail -60 <<<"$O"; echo "rc!=0"; exit 1; }
grep -E '^(STEP_|RENDERER_|FIRST_CRASH|BT:)' <<<"$O" | head -40
for s in b c e; do grep -qE "^STEP_${s}=ok" <<<"$O" || { echo "STEP_$s not ok"; exit 1; }; done
grep -qE '^FIRST_CRASH=none' <<<"$O" || { echo "still crashes"; exit 1; }
grep -qiE 'after T343' docs/research/phone-zero-copy.md || { echo "doc not updated"; exit 1; }
echo PASS
