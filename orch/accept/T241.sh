#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C.UTF-8; cd "$(git rev-parse --show-toplevel)"
ctest(){ local o r; o=$(cd native/lodos-wl && timeout 1500 cargo test --locked "$1" 2>&1); echo "$o" | grep -E "test result|^error" | head -3; echo "$o" | grep -q FAILED && return 1; r=$(echo "$o" | grep -oE "test result: ok\. [0-9]+ passed" | awk "{s+=\$4} END{print s+0}"); [ "$r" -ge "$2" ] || { echo "tests $r < $2"; return 1; }; }
paths(){ local bad=0 p; for p in $(grep -ohE "\`[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+\`" "$@" | tr -d "\`" | sort -u); do [ -e "$p" ] || { echo "missing path $p"; bad=1; }; done; return $bad; }
secs(){ local f=$1 h; shift; for h in "$@"; do grep -q "^## $h" $f || { echo "no section $h in $f"; return 1; }; done; }
n=0; for f in input_map ctl framebuffer; do c=$(grep -c '#\[test\]' native/lodos-wl/src/$f.rs || true); n=$((n+c)); done
base=$(git show HEAD~0:native/lodos-wl/src/input_map.rs 2>/dev/null | grep -c '#\[test\]' || true)
echo "tests in 3 modules: $n"; [ $n -ge 38 ] || exit 1
o=$(cd native/lodos-wl && timeout 1500 cargo test --locked --features headless -- --test-threads=1 2>&1); echo "$o" | grep -E "test result" | head -2; echo "$o" | grep -q FAILED && exit 1; r=$(echo "$o" | grep -oE "ok\. [0-9]+ passed" | awk "{s+=\$2} END{print s+0}"); [ $r -ge 70 ] || exit 1; echo PASS
