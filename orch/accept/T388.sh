#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
S=native/lodos-wl
grep -rqE 'fn [a-z_]*damage[a-z_]*\(' $S/tests || { echo "FAIL no damage test"; exit 1; }
O=$(cd $S && timeout 30m cargo test --release --features headless -- --nocapture 2>&1) || { tail -40 <<<"$O"; echo FAIL tests; exit 1; }
grep -q 'test result: ok' <<<"$O" && ! grep -qE 'test result: FAILED' <<<"$O" || { echo FAIL tests; exit 1; }
d=$(grep -oP 'DAMAGE_COPY_US=\K[0-9]+' <<<"$O" | head -1); f=$(grep -oP 'FULL_COPY_US=\K[0-9]+' <<<"$O" | head -1)
[ -n "$d" ] && [ -n "$f" ] && [ "$d" -gt 0 ] && [ $((d*5)) -lt "$f" ] || { echo "FAIL bench d=$d f=$f (need damage < full/5)"; exit 1; }
grep -q 'T388: DAMAGE_COPY_US=' docs/research/reuse-smooth-shm-present.md || { echo "FAIL doc line"; exit 1; }
echo "DAMAGE_COPY_US=$d FULL_COPY_US=$f"; echo PASS
