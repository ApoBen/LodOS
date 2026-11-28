#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
source orch/env.sh
test -f native/lodos-ime/tests/sock_e2e.rs
grep -q 'dry-run' native/lodos-ime/src/main.rs
grep -q 'ğşıİ' native/lodos-ime/tests/sock_e2e.rs
cd native/lodos-ime
O=$(timeout 15m cargo test --locked 2>&1) || { tail -40 <<<"$O"; echo "default tests fail"; exit 1; }
grep -E '^test result' <<<"$O"
grep -qE 'Running tests/sock_e2e' <<<"$O" || { echo "sock_e2e not run"; exit 1; }
O2=$(timeout 15m cargo test --locked --features wl --test sock_e2e 2>&1) || { tail -40 <<<"$O2"; echo "wl sock_e2e fail"; exit 1; }
grep -E '^test result' <<<"$O2"
tot=$(grep -E '^test result: ok' <<<"$O" | sed -E 's/.* ([0-9]+) passed.*/\1/' | awk '{s+=$1} END{print s+0}')
echo "passed=$tot"; [ "$tot" -ge 17 ]
echo PASS
