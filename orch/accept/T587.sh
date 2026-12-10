#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
f=tools/flatpak-bwrap-shim/README.md; [ "$(wc -l <$f)" -ge 12 ] || { echo short; exit 1; }
for s in What Why Build Test 'Used by'; do grep -q "^## $s" $f || { echo "missing $s"; exit 1; }; done
for p in $(grep -oE '(scripts|android|native|tools|guest|docs|patches|orch)/[A-Za-z0-9_./-]+' $f | sed 's/[.,)]*$//' | sort -u); do [ -e "$p" ] || { echo "cited path missing: $p"; exit 1; }; done
echo PASS
