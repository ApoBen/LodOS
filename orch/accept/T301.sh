#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
test -x scripts/test-systemd-shim.sh && test -s docs/research/systemd1-shim-smoke.md || { echo FAIL files; exit 1; }
timeout 120 scripts/test-systemd-shim.sh >/tmp/t301.log 2>&1 || { tail -20 /tmp/t301.log; echo FAIL; exit 1; }
echo PASS
