#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
for c in lodos-rootfs lodos-wine-launcher; do cargo clippy --offline --manifest-path native/$c/Cargo.toml --all-targets -- -D warnings >/dev/null 2>&1 || { echo "clippy fail $c"; exit 1; }; done
echo PASS
