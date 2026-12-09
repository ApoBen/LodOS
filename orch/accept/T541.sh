#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
[ "$(grep -rc '#\[test\]' native/lodos-wine-launcher | awk -F: '{s+=$2}END{print s}')" -ge 2 ] || { echo "need >=2 tests"; exit 1; }
nice -n 15 cargo test --offline --manifest-path native/lodos-wine-launcher/Cargo.toml  >/dev/null 2>&1 || { echo "cargo test fail"; exit 1; }
echo PASS
