#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
cargo fmt --manifest-path native/lodos-wl/Cargo.toml -- --check >/dev/null 2>&1 || { echo "fmt diff lodos-wl"; exit 1; }
echo PASS
