#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
F=docs/research/T434-wine-exec.md
[ -f $F ] || { echo "no $F"; exit 1; }
grep -qE '^REPO=.+/.+' $F || { echo "no REPO="; exit 1; }
grep -qE '^TAG=.+' $F || { echo "no TAG="; exit 1; }
grep -qE '^FIX_PLAN=.{30,}' $F || { echo "no concrete FIX_PLAN="; exit 1; }
grep -qE 'virtual\.c:[0-9]+|virtual\.c#L[0-9]+' $F || { echo "no virtual.c line reference"; exit 1; }
git ls-files build/research | grep -q . && { echo "third-party tree committed"; exit 1; }
echo PASS
