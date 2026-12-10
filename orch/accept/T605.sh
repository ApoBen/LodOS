#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)/native/lodos-init"
t=$(mktemp); cargo test --offline -q >$t 2>&1 || { tail -5 $t; rm -f $t; echo "cargo test fail"; exit 1; }
rm -f $t
[ "$(grep -c '#\[test\]' src/supervisor.rs)" -ge 14 ] || { echo "need >=14 #[test]"; exit 1; }
[ -z "$(git diff --name-only HEAD -- . ':!src/supervisor.rs' ':!Cargo.lock' ':!target')" ] || { echo "only src/supervisor.rs may change"; exit 1; }
echo PASS
