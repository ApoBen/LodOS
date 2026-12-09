#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
[ "$(grep -rc 'allow(dead_code)' native/lodos-wl/src | awk -F: '{s+=$2}END{print s}')" -le 1 ] || { echo "too many allow(dead_code)"; exit 1; }
for ft in "" "--features headless"; do nice -n 15 cargo clippy -q --offline --manifest-path native/lodos-wl/Cargo.toml --all-targets $ft -- -D warnings >/dev/null 2>&1 || { echo "clippy fail $ft"; exit 1; }; done
nice -n 15 cargo test -q --offline --manifest-path native/lodos-wl/Cargo.toml >/dev/null 2>&1 || { echo "test fail"; exit 1; }
echo PASS
