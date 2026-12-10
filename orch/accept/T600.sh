#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"
bad=0
for f in scripts/*.sh tools/*.sh tools/*/*.sh; do
  [ -f "$f" ] || continue
  if ! shellcheck -S warning -f gcc "$f" >/tmp/t600.$$ 2>&1; then echo "WARN $f"; head -2 /tmp/t600.$$; bad=1; fi
done
rm -f /tmp/t600.$$
[ "$bad" = 0 ] || exit 1
for f in scripts/*.sh tools/*.sh tools/*/*.sh; do [ -f "$f" ] && bash -n "$f" || true; done
echo PASS
