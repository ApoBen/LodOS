#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
# General Steam pipeline check over ALL installed Steam games (user 12-08: no per-game goals)
O=$(timeout 90m bash scripts/phone-steam-load-test.sh --all 2>&1) || { tail -40 <<<"$O"; echo "load test failed"; exit 1; }
grep -E '^(GAME|SUMMARY)' <<<"$O"
n=$(grep -c '^GAME ' <<<"$O"); [ "$n" -ge 2 ] || { echo "need >=2 installed games, got $n"; exit 1; }
! grep -E '^GAME ' <<<"$O" | grep -vqE 'EXE_OK=1 .*OVERLAY_OK=1 .*FIRST_FRAME=1 .*COLORS_OK=1 .*CLEAN_EXIT=1' || { echo "a game failed a pipeline check"; exit 1; }
[ -s docs/compat.md ] || { echo "no docs/compat.md"; exit 1; }
echo PASS
