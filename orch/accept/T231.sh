#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C.UTF-8; cd "$(git rev-parse --show-toplevel)"
ctest(){ local o r; o=$(cd native/lodos-wl && timeout 1500 cargo test --locked "$1" 2>&1); echo "$o" | grep -E "test result|^error" | head -3; echo "$o" | grep -q FAILED && return 1; r=$(echo "$o" | grep -oE "test result: ok\. [0-9]+ passed" | awk "{s+=\$4} END{print s+0}"); [ "$r" -ge "$2" ] || { echo "tests $r < $2"; return 1; }; }
paths(){ local bad=0 p; for p in $(grep -ohE "\`[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+\`" "$@" | tr -d "\`" | sort -u); do [ -e "$p" ] || { echo "missing path $p"; bad=1; }; done; return $bad; }
secs(){ local f=$1 h; shift; for h in "$@"; do grep -q "^## $h" $f || { echo "no section $h in $f"; return 1; }; done; }
f=native/lodos-wl/src/ahb_server.rs; [ -f $f ] && grep -q 'mod ahb_server' native/lodos-wl/src/lib.rs || exit 1
grep -q 'trait PresentSink' $f && grep -q seqpacket_pair $f || { echo api; exit 1; }
[ $(sed '/#\[cfg(test)\]/,$d' $f | grep -cE '\.unwrap\(\)|\.expect\(|panic!') = 0 ] || { echo "unwrap in non-test"; exit 1; }
ctest ahb_server 6; echo PASS
