#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)/native/lodos-init"
t=$(mktemp); cargo test --offline -q >$t 2>&1 || { tail -5 $t; rm -f $t; echo "cargo test fail"; exit 1; }
rm -f $t
[ "$(grep -c '#\[test\]' src/unit.rs)" -ge 12 ] || { echo "need >=12 #[test]"; exit 1; }
[ -z "$(git diff --name-only HEAD -- . ':!src/unit.rs' ':!Cargo.lock' ':!target')" ] || { echo "only src/unit.rs may change"; exit 1; }
echo PASS
