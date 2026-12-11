#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=native/lodos-wine-launcher/src/lib.rs
[ "$(grep -c '#\[test\]' $f)" -ge 8 ] || { echo "need >=8 tests (baseline 6)"; exit 1; }
[ "$(grep -c 'fn launcher_extra_' $f)" -ge 2 ] || { echo "need 2 launcher_extra_ tests"; exit 1; }
o="${TMPDIR:-/tmp}/T643.test"
cargo test --offline -q --manifest-path native/lodos-wine-launcher/Cargo.toml --lib >"$o" 2>&1 || { tail -15 "$o"; exit 1; }
grep -q 'test result: ok' "$o" || { tail -15 "$o"; exit 1; }
echo PASS
