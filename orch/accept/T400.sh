#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -lq 'native_fence\|NativeFenceFD' patches/wlroots/*.patch || { echo "FAIL no fence in wlroots patches"; exit 1; }
bash scripts/check-patches.sh >/dev/null || { echo "FAIL check-patches"; exit 1; }
O=$(cd native/lodos-wl && timeout 30m cargo test --release --features headless 2>&1) || { tail -30 <<<"$O"; echo FAIL tests; exit 1; }
D=$(mktemp -d); P=$(timeout 15m bash scripts/pc-phoc-ahb.sh on "$D" 2>&1) || { tail -30 <<<"$P"; echo "FAIL harness"; exit 1; }
f=$(grep -oP 'AHB_FENCE_PRESENTS=\K[0-9]+' <<<"$P" | tail -1)
[ -n "$f" ] && [ "$f" -gt 0 ] || { echo "FAIL fence presents=$f"; tail -15 <<<"$P"; exit 1; }
echo "AHB_FENCE_PRESENTS=$f"; echo PASS
