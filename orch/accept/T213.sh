#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
S=scripts/selftest.sh; [ -f $S ] || { echo "no selftest"; exit 1; }
O=$(timeout 900 bash $S 2>&1) || { echo "$O" | tail -15; echo "selftest failed"; exit 1; }
L=$(echo "$O" | tail -1); echo "$L"
[[ $L =~ ^SELFTEST\ pass=([0-9]+)\ fail=0\ skip=([0-9]+)$ ]] || { echo "bad summary"; exit 1; }
[ ${BASH_REMATCH[1]} -ge 5 ] || { echo "too few checks"; exit 1; }
for k in check-patch-docs vk-gap py_compile; do grep -q "$k" $S || { echo "selftest lacks $k"; exit 1; }; done
W=.github/workflows/ci.yml; [ -f $W ] || { echo "no ci.yml"; exit 1; }
grep -q 'scripts/selftest.sh' $W && grep -q 'actions/checkout@v' $W && grep -qi gradle $W || { echo "ci.yml content"; exit 1; }
python3 -I - <<'P' || { echo "ci.yml structure"; exit 1; }
t=open(".github/workflows/ci.yml").read()
assert "\t" not in t and "jobs:" in t and ("on:" in t or "'on':" in t or '"on":' in t)
P
[ -f docs/SELFTEST.md ] || { echo "no docs"; exit 1; }
echo PASS
