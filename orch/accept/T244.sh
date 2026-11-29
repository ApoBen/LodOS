#!/bin/bash
set -o pipefail; export LC_ALL=C; R=$(git rev-parse --show-toplevel); cd "$R/native/lodos-wl"
grep -q 'LODOS_AHB_WSI_SOCK' src/ahb_listen.rs || { echo "env not read"; exit 1; }
grep -q 'fn run_listener_at' src/ahb_listen.rs || { echo "no run_listener_at"; exit 1; }
grep -q 'accept4\|accept(' src/ahb_listen.rs || { echo "no accept loop"; exit 1; }
grep -q 'SOCK_SEQPACKET' <(sed -n '/mod tests/,$p' src/ahb_listen.rs) || { echo "test client not seqpacket"; exit 1; }
O=$(timeout 1200 cargo test --locked --features headless 2>&1); echo "$O" | grep -E 'test result|^error|panicked' | head -8
grep -q FAILED <<<"$O" && exit 1; grep -q '^error' <<<"$O" && exit 1
grep -q 'listener_accepts_one_session ... ok' <<<"$O" || { echo "session test not run/ok"; exit 1; }
n=$(grep -oE 'test result: ok\. [0-9]+ passed' <<<"$O" | awk '{s+=$4} END{print s+0}'); [ "$n" -ge 60 ] || { echo "tests $n"; exit 1; }
echo PASS
