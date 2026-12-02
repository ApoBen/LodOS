#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=$(sed -n '/^## T365 phone tawcroot A\/B/,/^## /p' docs/research/proot-overhead.md)
[ "$(grep -cE '^APP=.* RUNNER=tawcroot COLD_MS=[0-9]+ WARM_MS=[0-9]+' <<<"$S")" -ge 3 ] || { echo "<3 tawcroot rows"; exit 1; }
[ "$(grep -cE '^APP=.* RUNNER=proot COLD_MS=[0-9]+ WARM_MS=[0-9]+' <<<"$S")" -ge 3 ] || { echo "<3 proot rows"; exit 1; }
grep -qE '^VERDICT=(tawcroot-faster|no-gain|tawcroot-broken): .{15,}' <<<"$S" || { echo "no VERDICT"; exit 1; }
echo PASS
