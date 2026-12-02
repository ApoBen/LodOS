#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=$(sed -n '/^## T361 kbase BO export audit/,/^## /p' docs/research/phone-zero-copy.md)
for k in EXPORT_PATH FD_OWNER; do
  L=$(grep -m1 -E "^$k=" <<<"$S") || { echo "no $k"; exit 1; }
  P=$(sed -E "s/^$k=([^: ]+):([0-9]+).*/\1/" <<<"$L"); N=$(sed -E "s/^$k=([^: ]+):([0-9]+).*/\2/" <<<"$L")
  [ -f "$P" ] || { echo "$k cited file missing: $P"; exit 1; }
  [ "$N" -le "$(wc -l <"$P")" ] || { echo "$k line out of range"; exit 1; }
done
grep -qE '^VERDICT=(ok|fix-needed): .{20,}' <<<"$S" || { echo "no VERDICT"; exit 1; }
grep -qiE '^VERDICT=.*(unknown|unclear|TODO)' <<<"$S" && { echo "vague verdict"; exit 1; }
echo PASS
