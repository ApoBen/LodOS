#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
P=patches/proot/0003-seccomp-bpf-binary-search.patch
[ -s "$P" ] || { echo "no patch"; exit 1; }
grep -q '0003' scripts/build-proot.sh && grep -q '0003' scripts/build-proot-pc.sh || grep -q 'patches/proot/\*' scripts/build-proot-pc.sh || { echo "build scripts do not apply 0003"; exit 1; }
grep -q '0003' patches/proot/README.md || { echo "README lacks 0003"; exit 1; }
grep -qi 'proot.*0003\|0003.*proot\|bpf.*binary' UPSTREAM.md || { echo "no UPSTREAM row"; exit 1; }
bash scripts/build-proot-pc.sh >/tmp/T373.build.log 2>&1 || { tail -20 /tmp/T373.build.log; echo "build fail"; exit 1; }
[ -f scripts/proot-seccomp-equiv.sh ] || { echo "no equiv script"; exit 1; }
E=$(timeout 5m bash scripts/proot-seccomp-equiv.sh 2>&1 | grep -oE 'EQUIV_OK=[0-9]+' | tail -1)
echo "$E"; [ "${E#EQUIV_OK=}" -ge 300 ] 2>/dev/null || { echo "equivalence not proven"; exit 1; }
echo PASS
