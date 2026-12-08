#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
cd native/lodos-wl && cargo test -q 2>&1 | tail -3
! grep -n "unsafe impl Send for SharedPoolPtr" src/lib.rs
echo PASS
