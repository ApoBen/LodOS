#!/bin/bash
set -e
set -o pipefail
cd /mnt/SSD/LodOS
export CARGO_TARGET_DIR=/mnt/SSD/LodOS/build/ci-target
C=native/lodos-ime
test -f $C/Cargo.toml && test -f $C/Cargo.lock
V=docs/design/ime-vectors.txt
n=$(grep -c . $V); e=$(grep -c 'ERR' $V)
echo "vectors=$n err=$e"; [ "$n" -ge 18 ] && [ "$e" -ge 5 ]
grep -qF "$(printf 'ğşıİ' | base64)" $V || grep -qF 'ğşıİ' $V
cd $C
timeout 15m cargo test --locked >/tmp/T153.log 2>&1 || { tail -30 /tmp/T153.log; exit 1; }
t=$(grep -o '^test result: ok. [0-9]*' /tmp/T153.log | awk '{s+=$4} END{print s+0}')
grep -q 'test result: FAILED' /tmp/T153.log && exit 1
echo "tests=$t"; [ "$t" -ge 8 ]
grep -rq 'ime-vectors.txt' src
timeout 15m cargo build --locked --features wl >/tmp/T153b.log 2>&1 || { tail -30 /tmp/T153b.log; exit 1; }
grep -rq 'zwp_input_method_v2\|ZwpInputMethodV2' src
echo PASS
