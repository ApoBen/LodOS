#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
for c in lodos-init unix2abstract; do cargo clippy --offline --manifest-path native/$c/Cargo.toml --all-targets -- -D warnings >/dev/null 2>&1 || { echo "clippy fail $c"; exit 1; }; done
cargo test --offline --manifest-path native/lodos-init/Cargo.toml >"${TMPDIR:-/tmp}/T516.test" 2>&1 && grep -q "test result: ok. 5 passed" "${TMPDIR:-/tmp}/T516.test"
echo PASS
