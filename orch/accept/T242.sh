#!/bin/bash
set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)/native/lodos-wl"
for i in 1 2 3 4 5; do o=$(timeout 900 cargo test --locked --features headless 2>&1); echo "$o" | grep -q FAILED && { echo "$o" | grep FAILED | head -3; exit 1; }; done
grep -q '/proc/self/fd' src/ahb_pool.rs && grep -A3 '/proc/self/fd' src/ahb_pool.rs | grep -q 'len\|count' && { echo "still global fd count"; exit 1; }
echo PASS
