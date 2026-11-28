#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
f=native/lodos-wl/src/ahb_proto.rs; [ -f $f ] || { echo "no $f"; exit 1; }
grep -q 'mod ahb_proto' native/lodos-wl/src/lib.rs || { echo "not in lib.rs"; exit 1; }
git diff --quiet HEAD~20 -- native/lodos-wl/Cargo.lock 2>/dev/null || true
grep -q SCM_RIGHTS $f && grep -qiE 'SEQPACKET' $f || { echo "no scm/seqpacket"; exit 1; }
command -v cargo >/dev/null || { echo "cargo missing (coordinator must run)"; exit 1; }
O=$(cd native/lodos-wl && timeout 1200 cargo test --locked ahb_proto 2>&1); echo "$O" | grep -E 'test result|error' | head -5
n=$(echo "$O" | grep -oE 'test result: ok\. [0-9]+ passed' | awk '{s+=$4} END{print s+0}'); [ "$n" -ge 8 ] || { echo "tests $n"; exit 1; }
echo "$O" | grep -q 'FAILED' && exit 1
echo PASS
