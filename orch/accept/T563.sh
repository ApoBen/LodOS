#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
[ "$(grep -rc '#\[test\]' native/lodos-init | awk -F: '{s+=$2}END{print s}')" -ge 39 ] || { echo "need >=39 tests"; exit 1; }
nice -n 15 cargo test -q --offline --manifest-path native/lodos-init/Cargo.toml --lib >/dev/null 2>&1 || { echo "cargo test fail"; exit 1; }
echo PASS
