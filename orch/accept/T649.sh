#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
f=native/lodos-rootfs/src/lib.rs
[ "$(grep -c '#\[test\]' $f)" -ge 15 ] || { echo "need >=15 tests (baseline 13)"; exit 1; }
[ "$(grep -c 'fn rootfs_extra_' $f)" -ge 2 ] || { echo "need 2 rootfs_extra_ tests"; exit 1; }
o="${TMPDIR:-/tmp}/T649.test"
cargo test --offline -q --manifest-path native/lodos-rootfs/Cargo.toml --lib >"$o" 2>&1 || { tail -15 "$o"; exit 1; }
grep -q 'test result: ok' "$o" || { tail -15 "$o"; exit 1; }
echo PASS
