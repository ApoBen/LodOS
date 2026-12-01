#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
ls patches/systemd-user-shim/0003-*.patch >/dev/null || { echo FAIL patch; exit 1; }
grep -q '0003' patches/systemd-user-shim/README.md || { echo FAIL readme; exit 1; }
for k in ResetFailed UnsetAndSetEnvironment; do grep -q "$k" scripts/test-systemd-shim.sh || { echo FAIL assert $k; exit 1; }; done
timeout 300 scripts/test-systemd-shim.sh >/tmp/t307.log 2>&1 || { tail -20 /tmp/t307.log; echo FAIL; exit 1; }
echo PASS
