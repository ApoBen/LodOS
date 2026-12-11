#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=native/lodos-audio-relay/src/main.rs
[ "$(grep -c '#\[test\]' $f)" -ge 10 ] || { echo "need >=10 tests (baseline 8)"; exit 1; }
[ "$(grep -c 'fn relay_extra_' $f)" -ge 2 ] || { echo "need 2 relay_extra_ tests"; exit 1; }
o="${TMPDIR:-/tmp}/T642.test"
cargo test --offline -q --manifest-path native/lodos-audio-relay/Cargo.toml >"$o" 2>&1 || { tail -15 "$o"; exit 1; }
grep -q 'test result: ok' "$o" || { tail -15 "$o"; exit 1; }
echo PASS
