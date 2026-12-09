#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
F="scripts/phone-wx-domains.sh scripts/proot-bench.sh scripts/proot-fastfstat-check.sh scripts/proot-seccomp-equiv.sh scripts/selftest.sh scripts/selftest-systemctl-shim.sh scripts/stage-jnilibs.sh scripts/tablet-ahb-selftest.sh scripts/tablet-app-showcase.sh scripts/tablet-glmark2-diag.sh scripts/tablet-glmark2.sh scripts/tablet-guest-lib.sh scripts/tablet-guest-turnip.sh "
for f in $F; do bash -n $f || { echo "syntax $f"; exit 1; }; head -8 $f | grep -q '^# Usage:' || { echo "no Usage $f"; exit 1; }; done
[ -z "$(git diff -U0 HEAD -- $F | grep -E '^(-[^-]|\+[^+#])')" ] || { echo "non-comment change"; exit 1; }
echo PASS
