#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
f=native/flatpak-bwrap/droiddeck-bwrap; [ -s $f ] || { echo "not vendored"; exit 1; }
grep -qE 'DroidDeck@[0-9a-f]{7,}' $f || { echo "no pinned sha notice"; exit 1; }
[ -s native/flatpak-bwrap/lodos-bwrap-spawner.py ] || { echo "no spawner"; exit 1; }
[ -s patches/droiddeck/README.md ] || { echo "no patches/droiddeck/README.md"; exit 1; }
out=$(timeout 600 bash scripts/flatpak-spawner-selftest.sh 2>&1) || { echo "$out" | tail -20; echo "selftest rc!=0"; exit 1; }
echo "$out" | tail -5
grep -q 'SPAWN_OK=1' <<<"$out" || { echo SPAWN_OK; exit 1; }
grep -q 'EXIT_PASSTHROUGH=1' <<<"$out" || { echo EXIT_PASSTHROUGH; exit 1; }
grep -qE 'SPAWN_MS_AVG=[0-9]+' <<<"$out" || { echo SPAWN_MS_AVG; exit 1; }
d=docs/research/flatpak-proot.md
grep -q '^## T403 spawner' $d || { echo "no doc section"; exit 1; }
grep -qE '^FLATPAK_RUN=(ok|fail|skip)' $d || { echo FLATPAK_RUN; exit 1; }
grep -qE '^NEXT=.{10,}' $d || { echo NEXT; exit 1; }
echo PASS
