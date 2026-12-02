#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=$(sed -n '/^## T377 upstream kbase diff/,/^## T[0-9]/p' docs/research/phone-zero-copy.md)
[ -n "$S" ] || { echo "no section"; exit 1; }
grep -qE 'HEAD=[0-9a-f]{7,40}' <<<"$S" || { echo "no HEAD sha"; exit 1; }
grep -qE '^PORT=' <<<"$S" || { echo "no PORT= lines"; exit 1; }
grep -qE '^VERDICT=(port-[0-9]+|none) .{10,}' <<<"$S" || { echo "bad VERDICT"; exit 1; }
if grep -qE '^VERDICT=port' <<<"$S"; then grep -qE '^PORT=[^ ]+@[0-9a-f]{7,40} ' <<<"$S" || { echo "port verdict w/o PORT repo@sha"; exit 1; }; fi
[ "$(grep -oE 'https://github.com/[^ )]+' <<<"$S" | sort -u | wc -l)" -ge 2 ] || { echo "need >=2 github URLs"; exit 1; }
echo PASS
