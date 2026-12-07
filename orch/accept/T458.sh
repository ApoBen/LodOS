#!/bin/bash
set -e; cd "$(git rev-parse --show-toplevel)"
f=docs/research/system-driver-desktop.md
[ -s "$f" ] || { echo "no doc"; exit 1; }
grep -qE 'SHOW_IN_SETTINGS=(yes|no)' "$f" || { echo "no verdict"; exit 1; }
grep -qE 'FPS' "$f" && grep -qE 'SYS_ANR' "$f" || { echo "missing measurements"; exit 1; }
echo PASS
