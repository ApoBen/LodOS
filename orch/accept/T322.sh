#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
[ -f scripts/proot-bench.sh ] || { echo "no script"; exit 1; }
O=$(timeout 30m bash scripts/proot-bench.sh 2>&1) || { tail -40 <<<"$O"; echo "rc!=0"; exit 1; }
tail -8 <<<"$O"
grep -qP '^RUNNER=native FORK_EXEC_US=[0-9.]+ STAT_US=[0-9.]+ OPEN_US=[0-9.]+ PY_START_MS=[0-9.]+' <<<"$O" || { echo "no native row"; exit 1; }
grep -qP '^RUNNER=proot\S* FORK_EXEC_US=[0-9.]+ STAT_US=[0-9.]+' <<<"$O" || { echo "no proot row"; exit 1; }
D=docs/research/proot-overhead.md; [ -f $D ] || { echo "no doc"; exit 1; }
for s in '## Reuse' '## Recommendation' '## Tasks'; do grep -q "^$s" $D || { echo "missing $s"; exit 1; }; done
grep -qi tawcroot $D && grep -qiE 'license|lisans' $D || { echo "reuse incomplete"; exit 1; }
echo PASS
