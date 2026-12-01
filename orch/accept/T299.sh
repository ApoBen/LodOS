#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
ls patches/systemd-user-shim/0001-*.patch >/dev/null || { echo FAIL patch; exit 1; }
test -s patches/systemd-user-shim/README.md || { echo FAIL readme; exit 1; }
grep -q 'systemd-user-shim' UPSTREAM.md || { echo FAIL upstream; exit 1; }
cd third_party/src/systemd-user-shim
grep -rqi 'StartTransientUnit' src && grep -rqi 'SetEnvironment' src || { echo FAIL impl; exit 1; }
cargo test -q >/tmp/t299.log 2>&1 || { tail -20 /tmp/t299.log; echo FAIL; exit 1; }
echo PASS
