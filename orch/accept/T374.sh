#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
[ -s patches/proot/0003-seccomp-bpf-binary-search.patch ] || { echo "no 0003"; exit 1; }
S=$(sed -n '/^## T369 BPF binary search/,/^## T[0-9]/p' docs/research/proot-overhead.md)
[ "$(grep -c 'RUNNER=proot' <<<"$S")" -ge 2 ] || { echo "need before/after RUNNER=proot lines"; exit 1; }
grep -qE '^VERDICT=(gain|no-gain): .{10,}' <<<"$S" || { echo "no VERDICT"; exit 1; }
O=$(timeout 15m bash scripts/proot-bench.sh 2>&1) || { tail -10 <<<"$O"; echo "bench fail"; exit 1; }
grep -qE '^RUNNER=proot .*PY_START_MS=[0-9]+' <<<"$O" || { echo "patched proot bench broken"; exit 1; }
echo PASS
