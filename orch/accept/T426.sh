#!/bin/bash
set -eo pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
F=docs/research/gamenative-reuse.md
grep -q '## HUD for bionic wine (T426)' $F || { echo "no section"; exit 1; }
S=$(sed -n '/## HUD for bionic wine (T426)/,/^## [^H]/p' $F)
for k in '^HUD_REUSE=.+' '^HUD_CANDIDATES=.+' '^METRICS=.+' '^RECOMMEND=.{20,}'; do grep -qE "$k" <<<"$S" || { echo "missing $k"; exit 1; }; done
for f in fps frametime gpu_name cpu_load cpu_temp gpu_temp ram; do grep -E '^METRICS=' <<<"$S" | grep -q "$f:" || { echo "METRICS lacks $f"; exit 1; }; done
[ "$(grep -cE '([A-Za-z0-9_./-]+\.(c|cpp|h|java|kt|json):[0-9]+|https?://)' <<<"$S")" -ge 3 ] || { echo "need >=3 cites"; exit 1; }
echo PASS
