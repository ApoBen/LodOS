#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
bash scripts/build-wxtest.sh >/dev/null 2>&1 || { echo "build failed"; exit 1; }
D=docs/research/wine-android-wx-result.md
[ -s $D ] || { echo missing doc; exit 1; }
for c in a b c d e; do grep -qE "CASE.*\b$c=(ok|EACCES|[A-Z]+)" $D || { echo "case $c missing"; exit 1; }; done
grep -qE '^VERDICT: (execmod-confirmed|not-execmod|inconclusive)' $D || { echo "no VERDICT"; exit 1; }
grep -qi 'run-as' $D || { echo "must state run as app uid"; exit 1; }
echo PASS
