#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
F="scripts/tawcroot-bench.sh scripts/tablet-guest-lib.sh scripts/proot-seccomp-equiv.sh scripts/package-gpu-driver.sh scripts/guest-init.sh scripts/build-turnip-glibc.sh scripts/build-panvk-jim-glibc.sh"
shellcheck -S warning $F >/tmp/t578.sc 2>&1 || { head -20 /tmp/t578.sc; echo "shellcheck findings"; exit 1; }
for f in $F; do bash -n "$f" || { echo "syntax $f"; exit 1; }; done
echo PASS
