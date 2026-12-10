#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
for c in lodos-init lodos-rootfs lodos-ime lodos-audio lodos-audio-relay; do (cd native/$c && cargo clippy -q --all-targets -- -D warnings && cargo test -q 2>&1 | tail -25) || { echo "fail $c"; exit 1; }; done
echo PASS
