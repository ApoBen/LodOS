#!/bin/bash
set -e; set -o pipefail; export LC_ALL=C; cd "$(git rev-parse --show-toplevel)"; source orch/env.sh
O=$(timeout 60m bash scripts/phone-steam-test.sh 2>&1) || { tail -30 <<<"$O"; echo "steam test failed"; exit 1; }
grep -E '^(STEAM_|GC_STEAM)' <<<"$O"
grep -q '^STEAM_LOGGED_IN=1$' <<<"$O" || { echo "not logged in"; exit 1; }
i=$(grep -oP '^STEAM_INSTALLED=\K[0-9]+' <<<"$O"); g=$(grep -oP '^GC_STEAM_LISTED=\K[0-9]+' <<<"$O")
[ -n "$i" ] && [ "$i" -ge 1 ] && [ "$g" = "$i" ] || { echo "game center lists $g of $i installed"; exit 1; }
grep -q '^STEAM_LAUNCH_OK=1$' <<<"$O" || { echo "launch failed"; exit 1; }
[ -s docs/screens/T460-steam.png ] || { echo "no screenshot"; exit 1; }
! git grep -nIiE 'steam(guard)?_?(password|pass)=' -- . ':!third_party' >/dev/null || { echo "credential-like string committed"; exit 1; }
echo PASS
