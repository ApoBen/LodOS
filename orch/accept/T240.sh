#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C.UTF-8; cd "$(git rev-parse --show-toplevel)"
ctest(){ local o r; o=$(cd native/lodos-wl && timeout 1500 cargo test --locked "$1" 2>&1); echo "$o" | grep -E "test result|^error" | head -3; echo "$o" | grep -q FAILED && return 1; r=$(echo "$o" | grep -oE "test result: ok\. [0-9]+ passed" | awk "{s+=\$4} END{print s+0}"); [ "$r" -ge "$2" ] || { echo "tests $r < $2"; return 1; }; }
paths(){ local bad=0 p; for p in $(grep -ohE "\`[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+\`" "$@" | tr -d "\`" | sort -u); do [ -e "$p" ] || { echo "missing path $p"; bad=1; }; done; return $bad; }
secs(){ local f=$1 h; shift; for h in "$@"; do grep -q "^## $h" $f || { echo "no section $h in $f"; return 1; }; done; }
for f in docs/TROUBLESHOOTING.md docs/TROUBLESHOOTING.tr.md; do [ -f $f ] && [ $(grep -c '^### ' $f) -ge 25 ] || { echo "$f entries"; exit 1; }; done
[ $(grep -o '[ğüşıöçİ]' docs/TROUBLESHOOTING.tr.md | wc -l) -ge 150 ] || exit 1
for r in README.md README.tr.md docs/FAQ.md; do grep -q TROUBLESHOOTING $r || { echo "link $r"; exit 1; }; done
paths docs/TROUBLESHOOTING.md; echo PASS
