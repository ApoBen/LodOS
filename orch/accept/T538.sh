#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
cargo clippy --offline --manifest-path native/lodos-wl/Cargo.toml --all-targets -- -D warnings >/dev/null 2>&1 || { echo "clippy fail"; exit 1; }
cargo test --offline --manifest-path native/lodos-wl/Cargo.toml >/dev/null 2>&1 || { echo "test fail"; exit 1; }
echo PASS
