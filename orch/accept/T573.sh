#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
for c in lodos-init lodos-rootfs lodos-wine-launcher; do cargo fmt --manifest-path native/$c/Cargo.toml -- --check >/dev/null 2>&1 || { echo "fmt diff $c"; exit 1; }; done
echo PASS
