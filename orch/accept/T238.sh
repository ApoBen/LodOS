#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C.UTF-8; cd "$(git rev-parse --show-toplevel)"
ctest(){ local o r; o=$(cd native/lodos-wl && timeout 1500 cargo test --locked "$1" 2>&1); echo "$o" | grep -E "test result|^error" | head -3; echo "$o" | grep -q FAILED && return 1; r=$(echo "$o" | grep -oE "test result: ok\. [0-9]+ passed" | awk "{s+=\$4} END{print s+0}"); [ "$r" -ge "$2" ] || { echo "tests $r < $2"; return 1; }; }
paths(){ local bad=0 p; for p in $(grep -ohE "\`[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+\`" "$@" | tr -d "\`" | sort -u); do [ -e "$p" ] || { echo "missing path $p"; bad=1; }; done; return $bad; }
secs(){ local f=$1 h; shift; for h in "$@"; do grep -q "^## $h" $f || { echo "no section $h in $f"; return 1; }; done; }
[ -f tools/check-doc-links.py ] && [ -f tools/test_check_doc_links.py ] || exit 1
python3 tools/test_check_doc_links.py 2>&1 | tail -2
O=$(python3 -I tools/check-doc-links.py . 2>&1) || { echo "$O" | tail -8; exit 1; }
L=$(echo "$O" | tail -1); echo "$L"; [[ $L =~ ^LINKS\ checked=([0-9]+)\ broken=0$ ]] && [ ${BASH_REMATCH[1]} -ge 100 ] || exit 1
grep -q check-doc-links scripts/selftest.sh || exit 1; echo PASS
