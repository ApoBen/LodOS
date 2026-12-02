#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
D=docs/research/reuse-gpu-present.md
S=$(awk '/^## T316 zero-copy plan \(T351\)/,0' $D)
[ -n "$S" ] || { echo "no section"; exit 1; }
grep -q 'onn-native-gpu' <<<"$S" || { echo "onn-native-gpu not covered"; exit 1; }
grep -qE 'github.com/\S+@[0-9a-f]{7}' <<<"$S" || { echo "no url@commit"; exit 1; }
[ "$(grep -cE '^[0-9]+\. ' <<<"$S")" -ge 3 ] || { echo "<3 steps"; exit 1; }
grep -qE '^PLAN_VERDICT: (reuse|adapt|none) ' <<<"$S" || { echo "no PLAN_VERDICT"; exit 1; }
echo PASS
