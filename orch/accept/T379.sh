#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
adb get-state >/dev/null 2>&1 || { echo "phone offline"; exit 1; }
L=docs/research/T379-faultlog.txt
[ -s "$L" ] || { echo "no $L"; exit 1; }
grep -qE 'KBASE_FAULT exception=0x[0-9a-f]+' "$L" || { echo "no KBASE_FAULT line in log"; exit 1; }
[ "$(grep -c 'KBASE_BO op=' "$L")" -ge 3 ] || { echo "too few KBASE_BO lines"; exit 1; }
S=$(sed -n '/^## T379 fault capture/,/^## T[0-9]/p' docs/research/phone-zero-copy.md)
grep -qE '^FAULT_VA=0x[0-9a-f]+' <<<"$S" || { echo "no FAULT_VA"; exit 1; }
V=$(grep -oE '^FAULT_VA=0x[0-9a-f]+' <<<"$S" | cut -d= -f2)
[ "$((V))" != 0 ] || { echo "FAULT_VA is zero"; exit 1; }
grep -qi "$V" "$L" || { echo "FAULT_VA $V not in captured log"; exit 1; }
grep -qE '^BO_MATCH=.{4,}' <<<"$S" || { echo "no BO_MATCH"; exit 1; }
grep -qE '^HYPOTHESIS=.{20,}' <<<"$S" || { echo "no HYPOTHESIS"; exit 1; }
echo PASS
