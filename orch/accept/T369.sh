#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
P=patches/proot/0003-seccomp-bpf-binary-search.patch
[ -s "$P" ] || { echo "no patch"; exit 1; }
grep -q '0003' scripts/build-proot.sh && grep -q '0003' scripts/build-proot-pc.sh || grep -q 'patches/proot/\*' scripts/build-proot-pc.sh || { echo "build scripts do not apply 0003"; exit 1; }
grep -q '0003' patches/proot/README.md || { echo "README lacks 0003"; exit 1; }
grep -qi 'proot.*0003\|0003.*proot\|bpf.*binary' UPSTREAM.md || { echo "no UPSTREAM row"; exit 1; }
bash scripts/build-proot-pc.sh >/tmp/T369.build.log 2>&1 || { tail -20 /tmp/T369.build.log; echo "build fail"; exit 1; }
E=$(grep -rhoE 'EQUIV_OK=[0-9]+' /tmp/T369.build.log 2>/dev/null | tail -1)
if [ -z "$E" ]; then T=$(git ls-files | grep -iE 'seccomp.*(equiv|test)|bpf.*(equiv|test)' | head -1); [ -n "$T" ] || { echo "no equivalence test file"; exit 1; }
  case "$T" in *.sh) E=$(bash "$T" 2>&1 | grep -oE 'EQUIV_OK=[0-9]+' | tail -1);; *.py) E=$(python3 "$T" 2>&1 | grep -oE 'EQUIV_OK=[0-9]+' | tail -1);; *) echo "run equiv test via .sh/.py wrapper"; exit 1;; esac; fi
echo "$E"; [ "${E#EQUIV_OK=}" -ge 300 ] 2>/dev/null || { echo "equivalence not proven"; exit 1; }
S=$(sed -n '/^## T369 BPF binary search/,/^## T[0-9]/p' docs/research/proot-overhead.md)
[ "$(grep -c 'RUNNER=proot' <<<"$S")" -ge 2 ] || { echo "need before/after RUNNER=proot lines"; exit 1; }
grep -qE '^VERDICT=(gain|no-gain): .{10,}' <<<"$S" || { echo "no VERDICT"; exit 1; }
O=$(timeout 15m bash scripts/proot-bench.sh 2>&1) || { tail -10 <<<"$O"; echo "bench fail"; exit 1; }
grep -E '^RUNNER=proot' <<<"$O" | head -3
grep -qE '^RUNNER=proot .*PY_START_MS=[0-9]+' <<<"$O" || { echo "patched proot bench broken"; exit 1; }
echo PASS
