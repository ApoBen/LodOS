#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
ls patches/systemd-user-shim/0002-*.patch >/dev/null || { echo FAIL patch; exit 1; }
grep -q '0002' patches/systemd-user-shim/README.md || { echo FAIL readme; exit 1; }
grep -q 'NoSuchUnit' scripts/test-systemd-shim.sh || { echo FAIL assert; exit 1; }
timeout 300 scripts/test-systemd-shim.sh >/tmp/t304.log 2>&1 || { tail -20 /tmp/t304.log; echo FAIL; exit 1; }
echo PASS
