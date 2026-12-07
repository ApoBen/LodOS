#!/bin/bash
set -e; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
D=docs/research/gamenative-reuse.md; [ -s $D ] || { echo "no doc"; exit 1; }
for s in LAUNCH PLAN sha256 license; do grep -qi "$s" $D || { echo "doc lacks $s"; exit 1; }; done
[ -x scripts/fetch-gamenative.sh ] || { echo "no fetch script"; exit 1; }
timeout 60m bash scripts/fetch-gamenative.sh >/tmp/t407.log 2>&1 || { tail -20 /tmp/t407.log; echo "fetch failed"; exit 1; }
n=$(find build/gamenative -type f | wc -l); [ "$n" -gt 0 ] || { echo "nothing fetched"; exit 1; }
git ls-files build/gamenative | grep -q . && { echo "binaries committed"; exit 1; }
find build/gamenative -iname '*box64*' | grep -q . || { echo "no box64"; exit 1; }
find build/gamenative -ipath '*wine*' | grep -q . || { echo "no wine"; exit 1; }
echo PASS
