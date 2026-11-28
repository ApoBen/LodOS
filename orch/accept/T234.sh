#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C.UTF-8; cd "$(git rev-parse --show-toplevel)"
ctest(){ local o r; o=$(cd native/lodos-wl && timeout 1500 cargo test --locked "$1" 2>&1); echo "$o" | grep -E "test result|^error" | head -3; echo "$o" | grep -q FAILED && return 1; r=$(echo "$o" | grep -oE "test result: ok\. [0-9]+ passed" | awk "{s+=\$4} END{print s+0}"); [ "$r" -ge "$2" ] || { echo "tests $r < $2"; return 1; }; }
paths(){ local bad=0 p; for p in $(grep -ohE "\`[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+\`" "$@" | tr -d "\`" | sort -u); do [ -e "$p" ] || { echo "missing path $p"; bad=1; }; done; return $bad; }
secs(){ local f=$1 h; shift; for h in "$@"; do grep -q "^## $h" $f || { echo "no section $h in $f"; return 1; }; done; }
D=docs/research/guest-dmabuf-import.md; [ -f $D ] && [ $(wc -l < $D) -ge 150 ] || { echo short; exit 1; }
secs $D Summary "Turnip KGSL" "PanVK kbase" "Android AHB fd" Verdicts "Probe plan" References
[ $(grep -oE 'https?://[^ )]+' $D | sort -u | wc -l) -ge 12 ] || { echo links; exit 1; }
grep -q KGSL_USER_MEM_TYPE_DMABUF $D && grep -qE 'MEM_IMPORT|IMPORT_TYPE_UMM' $D || { echo "key evidence"; exit 1; }
paths $D; echo PASS
