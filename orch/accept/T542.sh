#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
[ "$(grep -rc '#\[test\]' native/lodos-audio-relay | awk -F: '{s+=$2}END{print s}')" -ge 5 ] || { echo "need >=5 tests"; exit 1; }
nice -n 15 cargo test --offline --manifest-path native/lodos-audio-relay/Cargo.toml  >/dev/null 2>&1 || { echo "cargo test fail"; exit 1; }
echo PASS
