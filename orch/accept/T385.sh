#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
adb get-state >/dev/null 2>&1 || { echo "phone offline"; exit 1; }
L=docs/research/T385-hang.txt
[ -s "$L" ] || { echo "no $L"; exit 1; }
[ $(( $(date +%s) - $(stat -c %Y "$L") )) -lt 10800 ] || { echo "$L stale"; exit 1; }
grep -qE 'import|KBASE_BO' "$L" || { echo "no import/BO lines"; exit 1; }
grep -qE 'wchan|syscall|#[0-9]+ +0x' "$L" || { echo "no thread stall evidence"; exit 1; }
S=$(sed -n '/^## T385 hang capture/,/^## T[0-9]/p' docs/research/phone-zero-copy.md)
V=$(grep -oE '^IMPORT_GPU_VA=[^ ]+' <<<"$S" | cut -d= -f2)
[ -n "$V" ] || { echo "no IMPORT_GPU_VA"; exit 1; }
if [ "$V" != cookie-used ]; then
  [[ "$V" =~ ^0x[0-9a-fA-F]+$ ]] || { echo "bad IMPORT_GPU_VA $V"; exit 1; }
  [ "$((V))" != 0 ] && [ "$((V))" != $((0x41000)) ] || { echo "IMPORT_GPU_VA is 0/cookie"; exit 1; }
  grep -qi "$V" "$L" || { echo "IMPORT_GPU_VA $V not in evidence"; exit 1; }
fi
grep -qE '^STALL_POINT=.{15,}' <<<"$S" || { echo "no STALL_POINT"; exit 1; }
grep -qE '^HYPOTHESIS=.{20,}' <<<"$S" || { echo "no HYPOTHESIS"; exit 1; }
echo PASS
