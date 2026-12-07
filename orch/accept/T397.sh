#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=docs/research/panvk-tiler-heap.md; [ -s $f ] || { echo "no doc"; exit 1; }
for k in SEARCHED UPSTREAM_FIX KNOB PLAN; do grep -qE "^$k=.{5,}" $f || { echo "missing $k"; exit 1; }; done
grep -qE '^OUR_CODE=[^ ]+\.(c|h):[A-Za-z_]+' $f || { echo "OUR_CODE not file:function"; exit 1; }
grep -qE '^VERDICT=(port|patch-own|env-only) .{15,}' $f || { echo "VERDICT"; exit 1; }
grep -qiE 'github.com|gitlab' $f || { echo "no sources"; exit 1; }
echo PASS
