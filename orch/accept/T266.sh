#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=scripts/parity-bench.sh
[ -x $S ] || { echo "no executable $S"; exit 1; }
bash -n $S
grep -q 'phone-run.sh' $S && grep -q 'pc-guest.sh' $S || { echo "must reuse pc-guest.sh/phone-run.sh"; exit 1; }
rm -f docs/parity/pc-$(date +%Y%m%d).tsv
timeout 900 $S pc
T=docs/parity/pc-$(date +%Y%m%d).tsv
[ -f $T ] || { echo "no $T"; exit 1; }
head -1 $T | grep -qP '^metric\thost_s\tguest_s\tratio$' || { echo "bad header"; exit 1; }
for m in cpu1 cpuN fs spawn; do
  r=$(awk -F'\t' -v m=$m '$1==m{print $4}' $T)
  echo "$r" | grep -qE '^[0-9]+\.[0-9]{2}$' || { echo "bad ratio for $m: '$r'"; exit 1; }
  awk -v r=$r 'BEGIN{exit !(r>0 && r<=3)}' || { echo "ratio out of range $m=$r"; exit 1; }
done
# proot must cost something on spawn; a ratio ~1 there means the guest side did not run in proot
awk -F'\t' '$1=="spawn"{exit !($4<0.95)}' $T || { echo "spawn ratio >=0.95: guest not really in proot?"; exit 1; }
echo PASS
