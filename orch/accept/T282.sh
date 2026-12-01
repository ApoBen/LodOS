#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)/native/lodos-w""l"
grep -rqE 'XKB_SOURCE' src || { echo "no XKB_SOURCE log"; exit 1; }
out=$(cargo test 2>&1 | tail -40) || { echo "$out"; echo "cargo test failed"; exit 1; }
echo "$out" | grep -E 'test result' | head
grep -qiE 'test .*xkb.*ok' <<<"$out" || { echo "no passing xkb test"; exit 1; }
echo PASS
