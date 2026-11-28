#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C.UTF-8; cd "$(git rev-parse --show-toplevel)"
ctest(){ local o r; o=$(cd native/lodos-wl && timeout 1500 cargo test --locked "$1" 2>&1); echo "$o" | grep -E "test result|^error" | head -3; echo "$o" | grep -q FAILED && return 1; r=$(echo "$o" | grep -oE "test result: ok\. [0-9]+ passed" | awk "{s+=\$4} END{print s+0}"); [ "$r" -ge "$2" ] || { echo "tests $r < $2"; return 1; }; }
paths(){ local bad=0 p; for p in $(grep -ohE "\`[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+\`" "$@" | tr -d "\`" | sort -u); do [ -e "$p" ] || { echo "missing path $p"; bad=1; }; done; return $bad; }
secs(){ local f=$1 h; shift; for h in "$@"; do grep -q "^## $h" $f || { echo "no section $h in $f"; return 1; }; done; }
for f in tools/frame-stats.py tools/test_frame_stats.py docs/PERF-LOG.md; do [ -f $f ] || { echo "no $f"; exit 1; }; done
[ $(ls tests/fixtures/frame-stats | wc -l) -ge 5 ] || exit 1
python3 tools/test_frame_stats.py 2>&1 | tail -2
W=$(mktemp); trap 'rm -f $W' EXIT; python3 -I -c 'import sys
t=0
for i in range(600): t+=16666667; print(f"FRAME t_ns={t} src=x")' > $W
O=$(python3 -I tools/frame-stats.py $W --json)
python3 -I -c 'import sys,re
s=sys.argv[1]; m=re.search(r"\"(avg_fps|fps|fps_avg|mean_fps)\": *([0-9.]+)",s)
assert m and abs(float(m.group(2))-60)<0.5, s[:300]' "$O" || { echo "60fps check failed"; exit 1; }
grep -q frame-stats scripts/selftest.sh || exit 1; echo PASS
