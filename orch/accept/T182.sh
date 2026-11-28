#!/bin/bash
set -e; set -o pipefail
cd /mnt/SSD/LodOS
D=docs/research/kbase-license.md; test -s $D
grep -q '^## Verdict' $D && grep -q '^## Next task' $D
grep -qiE 'syscall-note' $D || { echo "no UAPI header license analysis"; exit 1; }
grep -qiE 'icecream' $D || { echo "icecream95 lead not checked"; exit 1; }
[ "$(grep -cE 'github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+|gitlab\.freedesktop\.org/' $D)" -ge 4 ] || { echo "need >=4 repo refs"; exit 1; }
[ "$(grep -cE '^\|' $D)" -ge 5 ] || { echo "need candidate table"; exit 1; }
[ "$(wc -l <$D)" -ge 30 ] || { echo "too short"; exit 1; }
echo PASS
