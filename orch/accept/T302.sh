#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
test -x scripts/build-systemd-shim.sh || { echo FAIL script; exit 1; }
f=build/systemd-user-shim-aarch64
test -s $f || bash scripts/build-systemd-shim.sh >/tmp/t302.log 2>&1 || { tail -20 /tmp/t302.log; echo FAIL build; exit 1; }
file $f | grep -q 'ARM aarch64' || { echo FAIL arch; exit 1; }
echo PASS
