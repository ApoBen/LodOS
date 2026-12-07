#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
[ -x scripts/flatpak-run-test.sh ] || { echo "no scripts/flatpak-run-test.sh"; exit 1; }
out=$(timeout 600 scripts/flatpak-run-test.sh 2>&1) || { echo "$out" | tail -20; echo "run-test failed"; exit 1; }
echo "$out" | tail -8
grep -q '^LODOS_FP_OK' <<<"$out" || { echo "no LODOS_FP_OK from inside flatpak"; exit 1; }
grep -q '^FLATPAK_RUN=ok' <<<"$out" || { echo "no FLATPAK_RUN=ok"; exit 1; }
f=docs/research/flatpak-proot.md
grep -q '^## T406 real run' $f || { echo "no doc section"; exit 1; }
S=$(sed -n '/^## T406 real run/,$p' $f)
grep -qE '^FLATPAK_RUN=ok' <<<"$S" && grep -qE '^RUN_MS=[0-9]+' <<<"$S" && grep -qE '^UNSUPPORTED_BWRAP_OPS=.{3,}' <<<"$S" || { echo "doc keys"; exit 1; }
echo PASS
