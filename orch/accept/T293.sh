#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=docs/research/live-rotation.md
grep -q '^VERDICT:' $f && grep -qi 'reuse scan' $f && [ "$(wc -l <$f)" -ge 25 ] && echo PASS || { echo FAIL; exit 1; }
