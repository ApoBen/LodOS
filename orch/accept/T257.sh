#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
F=native/lodos-wl/src/ahb_listen.rs
grep -q 'pub fn slot_checksum' $F || { echo "no slot_checksum"; exit 1; }
grep -q 'AHB_WSI_SUM slot=' $F || { echo "no sum log"; exit 1; }
grep -q 'pread' $F || { echo "not reading via pread"; exit 1; }
grep -q '0x100000001b3' $F || { echo "not fnv1a64"; exit 1; }
cd native/lodos-wl
O=$(timeout 600 cargo test --locked --lib slot_checksum_matches_pattern -- --nocapture 2>&1); echo "$O" | tail -8
grep -qE 'SLOT_SUM_OK [0-9a-f]{16}' <<<"$O" || { echo "test line missing"; exit 1; }
grep -qE 'test result: ok\. [1-9][0-9]* passed' <<<"$O" || { echo "test not passed"; exit 1; }
O2=$(timeout 600 cargo test --locked --lib 2>&1); echo "$O2" | grep 'test result' | tail -2
grep -qE 'test result: ok\.' <<<"$O2" || { echo "lib tests regressed"; exit 1; }
echo PASS
