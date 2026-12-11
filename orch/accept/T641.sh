#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=THIRD_PARTY.md
for p in 'box64:MIT' 'dxvk:zlib' 'vkd3d:LGPL' 'mangohud:MIT' 'wine:LGPL' 'debian:'; do
  n=${p%%:*}; l=${p#*:}
  grep -i "$n" "$f" | grep -qi "$l" || { echo "missing $n ($l)"; exit 1; }
done
[ "$(git show HEAD:THIRD_PARTY.md | wc -l)" -le "$(wc -l <"$f")" ] || { echo "rows removed"; exit 1; }
echo PASS
