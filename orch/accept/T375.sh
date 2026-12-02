#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
S=$(sed -n '/^## T375 CSF 0xc1/,/^## T[0-9]/p' docs/research/phone-zero-copy.md)
[ -n "$S" ] || { echo "no section"; exit 1; }
grep -qE '^EXCEPTION=.{5,}' <<<"$S" || { echo "no EXCEPTION="; exit 1; }
grep -qE '^CAUSE=.{15,}' <<<"$S" || { echo "no CAUSE="; exit 1; }
[ "$(grep -oE 'https?://[^ )]+' <<<"$S" | sort -u | wc -l)" -ge 2 ] || { echo "need >=2 source URLs"; exit 1; }
grep -qE '^NEXT=.{15,}' <<<"$S" || { echo "no NEXT="; exit 1; }
echo PASS
