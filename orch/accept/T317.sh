#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
ls patches/systemd-user-shim/0007-*.patch >/dev/null || { echo FAIL patch; exit 1; }
grep -q '0007' patches/systemd-user-shim/README.md || { echo FAIL readme; exit 1; }
grep -q '0007' UPSTREAM.md || { echo FAIL upstream; exit 1; }
grep -q 'JobRemoved' patches/systemd-user-shim/0007-*.patch || { echo FAIL signal; exit 1; }
out=$(timeout 400 scripts/test-systemd-shim.sh 2>&1) || { tail -20 <<<"$out"; echo FAIL test; exit 1; }
grep -q '^JOBREMOVED_DONE=1' <<<"$out" || { tail -20 <<<"$out"; echo FAIL done; exit 1; }
grep -q '^JOBREMOVED_FAILED=1' <<<"$out" || { tail -20 <<<"$out"; echo FAIL failed; exit 1; }
echo PASS
