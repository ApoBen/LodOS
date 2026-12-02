#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=$(sed -n '/^## T364 tawcroot basic apps/,/^## /p' docs/research/app-startup-pc.md)
[ -n "$S" ] || { echo "no section"; exit 1; }
[ "$(grep -cE 'RUNNER=tawcroot.*APP=.*STATUS=' <<<"$S")" -ge 10 ] || { echo "<10 tawcroot APP rows"; exit 1; }
[ "$(grep -cE 'RUNNER=proot.*APP=.*STATUS=' <<<"$S")" -ge 10 ] || { echo "<10 proot APP rows"; exit 1; }
grep -qE '^SUMMARY tawcroot_ok=[0-9]+/[0-9]+ proot_ok=[0-9]+/[0-9]+' <<<"$S" || { echo "no SUMMARY"; exit 1; }
grep -qE '^VERDICT=(tawcroot-ready|tawcroot-gaps|proot-stays): .{15,}' <<<"$S" || { echo "no VERDICT"; exit 1; }
T=$(grep -oE 'tawcroot_ok=[0-9]+/[0-9]+' <<<"$S" | head -1 | cut -d= -f2); [ "${T%/*}" = "${T#*/}" ] || grep -q '^GAP ' <<<"$S" || { echo "failures but no GAP lines"; exit 1; }
echo PASS
