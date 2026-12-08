#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
grep -q "tests/gamecenter" scripts/selftest.sh
grep -q "tests/sudo" scripts/selftest.sh
out=$(bash scripts/selftest.sh 2>&1) || { tail -20 <<<"$out"; exit 1; }
grep -qE 'SELFTEST pass=[0-9]+ fail=0 ' <<<"$out"
w=$(cargo check --manifest-path native/lodos-ime/Cargo.toml --features wl 2>&1)
! grep -q "warning:" <<<"$w" || { echo "$w"; exit 1; }
echo PASS
