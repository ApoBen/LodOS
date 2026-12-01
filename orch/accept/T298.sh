#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
test -f third_party/src/systemd-user-shim/Cargo.toml || { echo FAIL clone; exit 1; }
grep -q 'systemd-user-shim' THIRD_PARTY.md || { echo FAIL THIRD_PARTY; exit 1; }
test -s docs/research/systemd1-shim-build.md || { echo FAIL doc; exit 1; }
(cd third_party/src/systemd-user-shim && cargo test -q >/tmp/t298.log 2>&1) || { tail -20 /tmp/t298.log; echo FAIL; exit 1; }
echo PASS
