#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
(cd native/lodos-ime && cargo clippy -q --all-targets -- -D warnings && cargo test -q 2>&1 | tail -3)
echo PASS
