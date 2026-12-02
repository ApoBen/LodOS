#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
ls patches/proot/0002-*.patch >/dev/null || { echo "no 0002"; exit 1; }
grep -q 'PROOT_FAST_FSTAT' patches/proot/0002-*.patch || { echo "no env flag in patch"; exit 1; }
grep -q '0002' patches/proot/README.md || { echo "README lacks 0002"; exit 1; }
O=$(timeout 30m bash scripts/build-proot-pc.sh 2>&1) || { tail -30 <<<"$O"; echo "build fail"; exit 1; }
P=build/proot/x86_64/proot; R=build/pc-rootfs
[ -x $P ] && [ -d $R/usr ] || { echo "missing proot/rootfs"; exit 1; }
g(){ env "$@" $P -0 --link2symlink -r $R -b /proc -b /dev /usr/bin/env -i PATH=/usr/bin:/bin "${CMD[@]}"; }
CMD=(stat -c %u /etc/passwd); U=$(g X=1 2>&1); [ "$U" = 0 ] || { echo "default uid=$U != 0"; exit 1; }
CMD=(apt-get --version); g PROOT_FAST_FSTAT=1 >/dev/null 2>&1 || { echo "apt fails w/ flag"; exit 1; }
CMD=(python3 -c pass); g PROOT_FAST_FSTAT=1 >/dev/null 2>&1 || { echo "python fails w/ flag"; exit 1; }
f(){ grep -P '^RUNNER=proot ' <<<"$1" | grep -oP 'FSTAT_US=\K[0-9.]+' | head -1; }
A=$(timeout 20m bash scripts/proot-bench.sh 2>&1) || { tail -20 <<<"$A"; echo "bench fail"; exit 1; }
B=$(PROOT_FAST_FSTAT=1 timeout 20m bash scripts/proot-bench.sh 2>&1) || { tail -20 <<<"$B"; echo "bench fail flag"; exit 1; }
a=$(f "$A"); b=$(f "$B"); echo "FSTAT_US off=$a on=$b"
[ -n "$a" ] && [ -n "$b" ] || { echo "no FSTAT_US"; exit 1; }
python3 -c "import sys; sys.exit(0 if float('$a') >= 3*float('$b') else 1)" || { echo "fstat not 3x faster"; exit 1; }
echo PASS
