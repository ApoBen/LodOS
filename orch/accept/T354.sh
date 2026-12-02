#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
D=docs/research/valve-arm64-steam.md; [ -f $D ] || { echo "no doc"; exit 1; }
for s in '## Findings' '## Reuse verdict' '## Tasks'; do grep -q "^$s" $D || { echo "missing $s"; exit 1; }; done
grep -qE 'https://github.com/[^ )]+' $D || { echo "no repo url"; exit 1; }
grep -qiE 'gamescope' $D && grep -qiE 'proton' $D && grep -qiE 'fex' $D || { echo "components missing"; exit 1; }
[ $(sed -n '/^## Tasks/,$p' $D | grep -cE '^[0-9]+\.') -ge 2 ] || { echo "need >=2 tasks"; exit 1; }
echo PASS
