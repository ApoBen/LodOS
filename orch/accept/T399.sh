#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
S=native/lodos-wl
! grep -qE 'INFLIGHT\.begin\(1,' $S/src/ahb_zc.rs || { echo "FAIL still 1 in flight"; exit 1; }
grep -q 'SEARCHED=' docs/research/zc-pacing.md || { echo "FAIL no reuse scan doc"; exit 1; }
O=$(cd $S && timeout 30m cargo test --release --features headless -- --nocapture 2>&1) || { tail -40 <<<"$O"; echo FAIL tests; exit 1; }
grep -q 'test result: ok' <<<"$O" && ! grep -q 'test result: FAILED' <<<"$O" || { echo FAIL tests; exit 1; }
m=$(grep -oP 'ZC_INFLIGHT_MAX=\K[0-9]+' <<<"$O" | head -1); b=$(grep -oP 'ZC_BLOCKED_PRESENTS=\K[0-9]+' <<<"$O" | head -1)
[ -n "$m" ] && [ "$m" -ge 2 ] && [ "$b" = 0 ] || { echo "FAIL sim inflight=$m blocked=$b"; exit 1; }
B=$(cd $S && timeout 30m cargo ndk -t arm64-v8a build --release 2>&1) || { tail -30 <<<"$B"; echo FAIL aarch64 build; exit 1; }
echo "ZC_INFLIGHT_MAX=$m ZC_BLOCKED_PRESENTS=$b"; echo PASS
