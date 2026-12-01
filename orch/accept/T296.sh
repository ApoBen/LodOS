#!/bin/bash
export LC_ALL=C; set -e
cd "$(git rev-parse --show-toplevel)"
f=docs/research/systemd1-dbus-shim.md
[ -s "$f" ] || { echo "FAIL: missing $f"; exit 1; }
grep -q '^VERDICT:' "$f" || { echo "FAIL: no VERDICT"; exit 1; }
grep -qi 'StartTransientUnit' "$f" || { echo "FAIL: no method list"; exit 1; }
[ "$(grep -c 'github.com' "$f")" -ge 3 ] || { echo "FAIL: <3 repos cited"; exit 1; }
echo PASS
