#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
for d in patches/*/; do
  n=$(basename $d); r=$d/README.md
  [ -f $r ] || { echo "no $r"; exit 1; }
  for h in What Why Test Upstreamable; do grep -qiE "^#+ .*$h" $r || { echo "$r missing $h"; exit 1; }; done
  grep -q "$n" UPSTREAM.md || { echo "UPSTREAM.md lacks $n"; exit 1; }
done
echo PASS
