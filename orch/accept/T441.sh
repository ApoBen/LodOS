#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
D=docs/research/gamenative-launch-chain.md
[ -f $D ] || { echo "no $D"; exit 1; }
for s in '## CHAIN' '## MISSING' '## ASSETS' '## T440 RECIPE'; do grep -qF "$s" $D || { echo "missing $s"; exit 1; }; done
n=$(grep -cE '[A-Za-z]+\.(java|kt):[0-9]+' $D || true); [ "$n" -ge 10 ] || { echo "need >=10 file:line refs, got $n"; exit 1; }
grep -qE 'XServerView' $D && grep -qE 'IN_VENDORED' $D && grep -qE 'MISSING' $D || { echo "no XServerView/IN_VENDORED/MISSING marks"; exit 1; }
# refs must exist in upstream source
bad=0; while read -r f l; do p=$(find build/research/gamenative-src/app/src -name "$f" | head -1); [ -n "$p" ] && [ "$(wc -l <"$p")" -ge "$l" ] || { echo "bad ref $f:$l"; bad=1; }; done < <(grep -oE '[A-Z][A-Za-z0-9]+\.(java|kt):[0-9]+' $D | sort -u | head -30 | tr ':' ' ')
[ $bad = 0 ] || exit 1
echo PASS
