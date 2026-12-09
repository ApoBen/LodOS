#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
[ "$(grep -rc '#\[test\]' native/lodos-ime | awk -F: '{s+=$2}END{print s}')" -ge 22 ] || { echo "need >=22 tests"; exit 1; }
nice -n 15 cargo test -q --offline --manifest-path native/lodos-ime/Cargo.toml  >/dev/null 2>&1 || { echo "cargo test fail"; exit 1; }
echo PASS
