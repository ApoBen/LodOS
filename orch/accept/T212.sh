#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
S=tools/license-audit.py; [ -f $S ] || { echo "no tool"; exit 1; }
set +e; O=$(python3 -I $S . 2>&1); rc=$?; set -e
L=$(echo "$O" | tail -1); echo "$L"
[[ $L =~ ^SUMMARY\ files=([0-9]+)\ own=([0-9]+)\ spdx=([0-9]+)\ nospdx=([0-9]+)\ thirdparty=([0-9]+)\ unknown=([0-9]+)\ incompat=([0-9]+)$ ]] || { echo "bad summary"; exit 1; }
f=${BASH_REMATCH[1]}; tp=${BASH_REMATCH[5]}; inc=${BASH_REMATCH[7]}
t=$(git ls-files | grep -vc '^orch/'); [ $f -ge $((t*9/10)) ] && [ $f -le $t ] || { echo "files=$f vs tracked $t"; exit 1; }
[ $tp -ge 3 ] || { echo "thirdparty too few"; exit 1; }
{ [ $inc = 0 ] && [ $rc = 0 ]; } || { [ $inc -gt 0 ] && [ $rc = 2 ]; } || { echo "rc=$rc incompat=$inc mismatch"; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT; python3 -I $S . --markdown $W/r.md >/dev/null 2>&1 || true
[ -s $W/r.md ] && grep -q '|' $W/r.md || { echo "--markdown broken"; exit 1; }
[ -f docs/LICENSE-AUDIT.md ] && [ $(grep -c '^|' docs/LICENSE-AUDIT.md) -ge 6 ] || { echo "report thin"; exit 1; }
for d in third_party/*/; do n=$(basename $d); grep -qi "$n" docs/LICENSE-AUDIT.md || { echo "report lacks $n"; exit 1; }; done
git diff --quiet HEAD -- 'patches/*.patch' 'patches/**/*.patch' || { echo "patches modified"; exit 1; }
echo PASS
