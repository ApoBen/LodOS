#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
test -x scripts/pc-systemd-shim-session.sh || { echo FAIL script; exit 1; }
test -s docs/research/systemd1-shim-consumers.md || { echo FAIL doc; exit 1; }
timeout 600 scripts/pc-systemd-shim-session.sh 2>&1 | tee /tmp/t308.log | tail -5
grep -q 'SHIM_SESSION=PASS' /tmp/t308.log || { echo FAIL; exit 1; }
echo PASS
