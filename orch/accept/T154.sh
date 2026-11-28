#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
export CARGO_TARGET_DIR=/mnt/SSD/LodOS/build/ci-target
C=native/lodos-ime
test -f $C/src/keys.rs
! grep -q 'not implemented yet' $C/src/im.rs || { echo "Key still dropped"; exit 1; }
grep -qE 'zwp_virtual_keyboard|ZwpVirtualKeyboard' $C/src/im.rs
grep -qE 'memfd|MemFd|memfd_create' $C/src/im.rs
grep -qi '^#*.*keys' docs/design/ime-bridge.md
cd $C
timeout 15m cargo test --locked >/tmp/T154.log 2>&1 || { tail -30 /tmp/T154.log; exit 1; }
! grep -q 'test result: FAILED' /tmp/T154.log
t=$(grep -o '^test result: ok. [0-9]*' /tmp/T154.log | awk '{s+=$4} END{print s+0}')
k=$(grep -cE '^test keys::' /tmp/T154.log || true)
echo "tests=$t keys=$k"; [ "$t" -ge 15 ] && [ "$k" -ge 3 ]
timeout 15m cargo build --locked --features wl >/tmp/T154b.log 2>&1 || { tail -30 /tmp/T154b.log; exit 1; }
echo PASS
