#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 40m bash scripts/phone-gpu-ladder.sh 2>&1) || { tail -60 <<<"$O"; echo "rc!=0"; exit 1; }
grep -E '^(STEP_|RENDERER_|FIRST_CRASH|BT:)' <<<"$O" | head -40
for s in a b c d e; do grep -qE "^STEP_${s}=(ok|crash|fail)" <<<"$O" || { echo "missing STEP_$s"; exit 1; }; done
fc=$(grep -oP '^FIRST_CRASH=\K\S+' <<<"$O") || { echo "no FIRST_CRASH"; exit 1; }
if [ "$fc" != none ]; then
  n=$(grep -E '^BT: #[0-9]+ ' <<<"$O" | grep -vE '^BT: #[0-9]+ \?\?' | wc -l)
  [ "$n" -ge 3 ] || { echo "backtrace lacks >=3 symbolized frames ($n)"; exit 1; }
fi
grep -q '^## GPU crash ladder' docs/research/phone-zero-copy.md || { echo "doc section missing"; exit 1; }
echo PASS
