#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
out=$(timeout 600 scripts/phone-systemd-shim-smoke.sh 2>&1) || { echo "$out"|tail -20; echo FAIL; exit 1; }
echo "$out" | grep -q 'SHIM_SMOKE=PASS' || { echo "$out"|tail -20; echo FAIL; exit 1; }
echo PASS
