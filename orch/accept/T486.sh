#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
(cd native/lodos-rootfs && cargo test -q 2>&1 | tail -5)
grep -qiE "sparse" native/lodos-rootfs/src/lib.rs
echo PASS
